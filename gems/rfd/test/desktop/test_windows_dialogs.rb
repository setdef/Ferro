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
# The dialog is a MessageBoxW, whose buttons carry the system's labels
# whatever the custom ones say, and whose answers are the standard
# results (rfd 0.18.0 src/backend/win_cid/message_dialog.rs:43-51, :204-222).
# rfd's common-controls-v6 feature, which would show the custom labels,
# is not built (plan 021, decision 8).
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
    end
  RUBY

  def setup
    skip_unless_platform(:windows)
  end

  # Shows a dialog with the title +title+ and +buttons+ (a MessageButtons
  # expression), presses the button labelled +label+, and returns the
  # result's text and the labels the dialog showed.
  private def press(title, buttons, label)
    (result, labels), = in_child(<<~RUBY)
      #{WIN32}
      pressed = Dialogs.press(#{title.inspect}, #{label.inspect})
      result = Ferro::Rfd::MessageDialog.new
        .set_title(#{title.inspect})
        .set_description("ferro-rfd test: this closes itself")
        .set_buttons(Ferro::Rfd::MessageButtons::#{buttons})
        .show
      [result.to_s, pressed.value]
    RUBY
    [result, labels]
  end

  def test_ok_cancel_custom_shows_ok_and_cancel_and_answers_the_standard_result
    result, labels = press("ferro-rfd ok cancel", %(OkCancelCustom.new("Save", "Discard")), "Cancel")

    assert_equal "Cancel", result
    assert_equal %w[Cancel OK], labels.sort
  end

  def test_ok_custom_shows_ok_and_answers_ok
    result, labels = press("ferro-rfd ok", %(OkCustom.new("Got it")), "OK")

    assert_equal "Ok", result
    assert_equal ["OK"], labels
  end

  def test_yes_no_cancel_custom_shows_yes_no_and_cancel_and_answers_the_standard_result
    result, labels = press("ferro-rfd yes no cancel", %(YesNoCancelCustom.new("Save", "Discard", "Stay")), "No")

    assert_equal "No", result
    assert_equal %w[Cancel No Yes], labels.sort
  end
end
