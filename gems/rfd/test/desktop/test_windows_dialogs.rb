# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"

# Real Windows message dialogs that close themselves. While the dialog
# runs its modal loop on the main thread, another Ruby thread finds its
# window by the title the test gave it, reads the labels on its buttons
# through Fiddle, and posts a click (BM_CLICK) to the one the test names.
# That thread runs only if the dialog released the GVL. A posted message
# needs no input focus, so it works on a desktop of the run's own. Each
# runs in a child process, so a dialog that stays open is killed with it.
#
# By default the dialog is a MessageBoxW, whose buttons carry the
# system's labels whatever the custom ones say, and whose answers are the
# standard results (rfd 0.18.0 src/backend/win_cid/message_dialog.rs:43-51,
# :204-222). Built with rfd's common-controls-v6 feature, it is a task
# dialog, whose buttons carry the custom labels and answer Custom with the
# label pressed (:70-198); the extension then loads in a stock ruby.exe
# through the manifest it carries (gems/rfd/docs/contributors/design.md,
# "common-controls-v6"). Each build runs
# its own side's tests.
class TestWindowsDialogs < Minitest::Test
  include RfdSuite

  # Defines Dialogs.press in the child: waits for the window titled
  # +title+, collects the text of every button in it, and posts a click to
  # the one whose text, without its accelerator ampersand, is +label+.
  # Returns the labels seen, or raises with every window text it saw.
  WIN32 = <<~RUBY
    require "fiddle"
    module Dialogs
      USER32 = Fiddle.dlopen("user32.dll")
      def self.function(name, arguments, result = Fiddle::TYPE_VOIDP)
        Fiddle::Function.new(USER32[name], arguments, result)
      end
      FIND_WINDOW = function("FindWindowW", [Fiddle::TYPE_VOIDP, Fiddle::TYPE_VOIDP])
      FIND_CHILD = function("FindWindowExW", [Fiddle::TYPE_VOIDP] * 4)
      CLASS_NAME = function("GetClassNameW", [Fiddle::TYPE_VOIDP, Fiddle::TYPE_VOIDP, Fiddle::TYPE_INT], Fiddle::TYPE_INT)
      WINDOW_TEXT = function("GetWindowTextW", [Fiddle::TYPE_VOIDP, Fiddle::TYPE_VOIDP, Fiddle::TYPE_INT], Fiddle::TYPE_INT)
      POST = function("PostMessageW", [Fiddle::TYPE_VOIDP, Fiddle::TYPE_UINT, Fiddle::TYPE_UINTPTR_T, Fiddle::TYPE_INTPTR_T], Fiddle::TYPE_INT)
      BM_CLICK = 0x00F5
      WM_CLOSE = 0x0010

      def self.wide(text)
        "\#{text}\\0".encode("UTF-16LE")
      end

      def self.read(call, window)
        buffer = Fiddle::Pointer.malloc(1024)
        length = call.call(window, buffer, 512)
        buffer[0, length * 2].force_encoding("UTF-16LE").encode("UTF-8")
      end

      # Every window under +parent+, as [handle, class, text].
      def self.descendants(parent, found = [])
        child = nil
        loop do
          child = FIND_CHILD.call(parent, child, nil, nil)
          break if child.null?

          found << [child, read(CLASS_NAME, child), read(WINDOW_TEXT, child)]
          descendants(child, found)
        end
        found
      end

      def self.press(title, label)
        Thread.new do
          deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 20
          dialog = nil
          until (dialog = FIND_WINDOW.call(nil, wide(title))) && !dialog.null?
            raise "no window titled \#{title.inspect}" if Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
            sleep 0.1
          end
          # The window exists before its buttons do, and on a busy machine
          # the buttons can take longer than any fixed sleep.
          until descendants(dialog).any? { |_, kind, _| kind == "Button" }
            break if Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
            sleep 0.1
          end
          sleep 0.5
          windows = descendants(dialog)
          buttons = windows.select { |_, kind, _| kind == "Button" }.map { |handle, _, text| [handle, text.delete("&")] }
          target = buttons.find { |_, text| text == label }
          unless target
            POST.call(dialog, WM_CLOSE, 0, 0)
            raise "no button \#{label.inspect} in \#{windows.map { |_, kind, text| [kind, text] }.inspect}"
          end
          POST.call(target[0], BM_CLICK, 0, 0)
          buttons.map(&:last)
        end
      end

      # Waits for the window titled +title+ and posts WM_CLOSE to it, which
      # a file dialog answers as Cancel.
      def self.close(title)
        Thread.new do
          deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 20
          dialog = nil
          until (dialog = FIND_WINDOW.call(nil, wide(title))) && !dialog.null?
            raise "no window titled \#{title.inspect}" if Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
            sleep 0.1
          end
          sleep 0.5
          POST.call(dialog, WM_CLOSE, 0, 0)
          true
        end
      end
    end
  RUBY

  # Whether rfd shows task dialogs, built with common-controls-v6.
  TASK_DIALOGS = FEATURES.include?("common-controls-v6")

  def setup
    skip_unless_platform(:windows)
  end

  private def skip_unless_task_dialogs
    skip "rfd's task dialogs need common-controls-v6; this build: #{FEATURES.inspect}" unless TASK_DIALOGS
  end

  private def skip_with_task_dialogs
    skip "built with common-controls-v6, which shows task dialogs" if TASK_DIALOGS
  end

  # Shows a dialog with the title +title+ and +buttons+ (a MessageButtons
  # expression), presses the button labelled +label+, and returns the
  # result's text and the labels the dialog showed.
  # With +thread+, the dialog runs on a Ruby thread of its own rather than
  # the main one.
  private def press(title, buttons, label, thread: false)
    (result, labels), = in_child(<<~RUBY)
      #{WIN32}
      pressed = Dialogs.press(#{title.inspect}, #{label.inspect})
      show = lambda do
        Ferro::Rfd::MessageDialog.new
          .set_title(#{title.inspect})
          .set_description("ferro-rfd test: this closes itself")
          .set_buttons(Ferro::Rfd::MessageButtons::#{buttons})
          .show
      end
      result = #{thread} ? Thread.new(&show).value : show.call
      [result.to_s, pressed.value]
    RUBY
    [result, labels]
  end

  def test_ok_cancel_custom_shows_ok_and_cancel_and_answers_the_standard_result
    skip_with_task_dialogs
    result, labels = press("ferro-rfd ok cancel", %(OkCancelCustom.new("Save", "Discard")), "Cancel")

    assert_equal "Cancel", result
    assert_equal %w[Cancel OK], labels.sort
  end

  def test_ok_custom_shows_ok_and_answers_ok
    skip_with_task_dialogs
    result, labels = press("ferro-rfd ok", %(OkCustom.new("Got it")), "OK")

    assert_equal "Ok", result
    assert_equal ["OK"], labels
  end

  def test_yes_no_cancel_custom_shows_yes_no_and_cancel_and_answers_the_standard_result
    skip_with_task_dialogs
    result, labels = press("ferro-rfd yes no cancel", %(YesNoCancelCustom.new("Save", "Discard", "Stay")), "No")

    assert_equal "No", result
    assert_equal %w[Cancel No Yes], labels.sort
  end

  def test_a_task_dialog_shows_ok_cancel_customs_labels_and_answers_the_one_pressed
    skip_unless_task_dialogs
    result, labels = press("ferro-rfd task ok cancel", %(OkCancelCustom.new("Save", "Discard")), "Discard")

    assert_equal "Custom(Discard)", result
    assert_equal %w[Discard Save], labels.sort
  end

  def test_a_task_dialog_shows_ok_customs_label_and_answers_it
    skip_unless_task_dialogs
    result, labels = press("ferro-rfd task ok", %(OkCustom.new("Got it")), "Got it")

    assert_equal "Custom(Got it)", result
    assert_equal ["Got it"], labels
  end

  def test_a_task_dialog_on_another_thread_shows_yes_no_cancel_customs_labels
    skip_unless_task_dialogs
    result, labels = press("ferro-rfd task yes no cancel", %(YesNoCancelCustom.new("Keep", "Drop", "Stay")), "Drop",
      thread: true)

    assert_equal "Custom(Drop)", result
    assert_equal %w[Drop Keep Stay], labels.sort
  end

  def test_a_task_dialog_answers_a_standard_set_with_the_standard_result
    skip_unless_task_dialogs
    result, labels = press("ferro-rfd task yes no", "YesNo", "No")

    assert_equal "No", result
    assert_equal %w[No Yes], labels.sort
  end

  # A sync terminal method uses the dialog up (src/file_dialog.rs:144-201,
  # src/message_dialog.rs:81-84), after it shows a real dialog here. The
  # core suite checks the same where no dialog opens (SYNC_SHOWS_A_DIALOG).
  def test_a_sync_file_dialog_is_used_up_by_the_call_that_shows_it
    (messages, answer), = in_child(<<~RUBY)
      #{WIN32}
      subject = Ferro::Rfd::FileDialog.new.set_title("ferro-rfd used up")
      closer = Dialogs.close("ferro-rfd used up")
      answer = subject.pick_file
      closer.value
      calls = %i[pick_file pick_files pick_folder pick_folders save_file debug]
      messages = calls.map do |call|
        subject.public_send(call)
      rescue IOError => e
        e.message
      end
      setters = [-> { subject.set_title("again") }, -> { subject.add_filter("text", ["txt"]) },
        -> { subject.set_directory("d") }, -> { subject.set_file_name("f") }, -> { subject.dup.debug }].map do |call|
        call.call
      rescue IOError => e
        e.message
      end
      [messages + setters, answer]
    RUBY

    assert_nil answer
    assert_equal ["Ferro::Rfd::FileDialog consumed by FileDialog#pick_file"], messages.uniq
    assert_equal 11, messages.size
  end

  # A copy made before the terminal call is unused, as rfd's Clone is: it
  # shows its own dialog.
  def test_a_copy_made_first_shows_its_own_sync_file_dialog
    (first, second), = in_child(<<~RUBY)
      #{WIN32}
      subject = Ferro::Rfd::FileDialog.new.set_title("ferro-rfd copy")
      copy = subject.dup
      closer = Dialogs.close("ferro-rfd copy")
      first = subject.save_file
      closer.value
      closer = Dialogs.close("ferro-rfd copy")
      second = copy.save_file
      closer.value
      [first, second]
    RUBY

    assert_nil first
    assert_nil second
  end

  # A frozen dialog is not used up (docs/contributors/design/translation.md,
  # the consumed-value row): it shows its dialog at each call.
  def test_a_frozen_sync_file_dialog_shows_at_each_call
    (first, second), = in_child(<<~RUBY)
      #{WIN32}
      frozen = Ferro::Rfd::FileDialog.new.set_title("ferro-rfd frozen").freeze
      2.times.map do
        closer = Dialogs.close("ferro-rfd frozen")
        answer = frozen.save_file
        closer.value
        answer
      end
    RUBY

    assert_nil first
    assert_nil second
  end

  def test_a_sync_message_is_used_up_by_the_call_that_shows_it
    (answer, messages), = in_child(<<~RUBY)
      #{WIN32}
      subject = Ferro::Rfd::MessageDialog.new.set_title("ferro-rfd message used up")
        .set_description("ferro-rfd test: this closes itself")
      pressed = Dialogs.press("ferro-rfd message used up", "OK")
      answer = subject.show.to_s
      pressed.value
      messages = %i[show debug].map do |call|
        subject.public_send(call)
      rescue IOError => e
        e.message
      end
      [answer, messages]
    RUBY

    assert_equal "Ok", answer
    assert_equal ["Ferro::Rfd::MessageDialog consumed by MessageDialog#show"], messages.uniq
  end
end
