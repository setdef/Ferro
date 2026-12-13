# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"

# The GTK backends are Linux's, and a build chooses one at install, so the file
# runs for those builds and no others.
return unless RfdSuite::PLATFORM == :linux && RfdSuite::FEATURES.intersect?(%w[gtk3 gtk4])

# Real GTK dialogs, for a build that chose rfd's GTK3 or GTK4 backend at install
# (gems/rfd/docs/contributors/design.md, "The GTK backends"). rfd runs GTK on a
# thread of its own (src/backend/gtk3/utils.rs:17-50,
# src/backend/gtk4.rs:15-43), which opens the dialog on the X display. While it
# is open, another Ruby thread finds the child's window with xdotool, focuses
# it, and presses Escape, again until the dialog closes; that thread runs only
# if the dialog released the GVL, so a dialog that held it would never close,
# and the child would be killed. D-Bus points at nothing, so GTK shows its own
# dialog rather than asking a portal, and GTK draws with Cairo and skips the
# accessibility bus, which an X server with no session lacks.
class TestGtkDialogs < Minitest::Test
  include RfdSuite

  # The child's environment for GTK on a bare X server.
  GTK_ENV = {
    "GDK_BACKEND" => "x11",
    "GSK_RENDERER" => "cairo",
    "GTK_A11Y" => "none",
    "NO_AT_BRIDGE" => "1",
  }.freeze

  # Defines close_with_escape in the child: until the block says the
  # dialog is done, presses Escape on the child's visible windows every
  # 0.3 seconds, and counts the presses.
  CLOSER = <<~RUBY
    def close_with_escape(done)
      Thread.new do
        presses = 0
        until done.call
          sleep 0.3
          windows = IO.popen(["xdotool", "search", "--onlyvisible", "--pid", Process.pid.to_s], err: File::NULL, &:read)
          next if windows.split.empty?

          system("xdotool", "windowfocus", "--sync", windows.split.first, "key", "--clearmodifiers", "Escape",
            err: File::NULL)
          presses += 1
        end
        presses
      end
    end
  RUBY

  def setup
    assert ENV["DISPLAY"], "the gate starts an X display for these tests (docs/contributors/design/gate.md, " \
      '"The desktop tests"), and this process has none'
    @dir = Dir.mktmpdir("ferro-rfd-gtk")
  end

  def teardown
    FileUtils.remove_entry(@dir) if @dir
  end

  private def gtk(script)
    value, = in_child("require \"tmpdir\"\n#{CLOSER}\n#{script}",
      GTK_ENV.merge("DBUS_SESSION_BUS_ADDRESS" => "unix:path=#{@dir}/no-bus"))
    value
  end

  def test_a_sync_file_dialog_opens_lets_other_threads_run_and_returns_nil_when_cancelled
    path, presses, ticks = gtk(<<~RUBY)
      done = false
      ticks = 0
      Thread.new { loop { ticks += 1; sleep 0.01 } }
      closer = close_with_escape(-> { done })
      path = Ferro::Rfd::FileDialog.new.set_title("ferro-rfd").set_directory(Dir.tmpdir).pick_file
      done = true
      [path, closer.value, ticks]
    RUBY

    assert_nil path
    assert_operator presses, :>=, 1
    assert_operator ticks, :>=, 20
  end

  # The GTK backends start the dialog as the future is made
  # (src/backend/gtk3/gtk_future.rs:54-65, src/backend/gtk4.rs:61-72);
  # Future#value waits for it.
  def test_an_async_folder_dialog_returns_nil_when_cancelled
    handle, presses = gtk(<<~RUBY)
      done = false
      closer = close_with_escape(-> { done })
      handle = Ferro::Rfd::AsyncFileDialog.new.set_title("ferro-rfd").pick_folder.value
      done = true
      [handle, closer.value]
    RUBY

    assert_nil handle
    assert_operator presses, :>=, 1
  end

  # Escape closes a message as Cancel in both backends: GTK3 maps the
  # close to Cancel (src/backend/gtk3/message_dialog.rs:130-161), and
  # GTK4 answers the cancel button, which rfd maps to Cancel for OkCancel
  # (src/backend/gtk4.rs:289-311, :356-364).
  def test_a_message_returns_cancel_when_closed
    result, presses = gtk(<<~RUBY)
      done = false
      closer = close_with_escape(-> { done })
      result = Ferro::Rfd::MessageDialog.new.set_title("ferro-rfd").set_description("Close me")
        .set_buttons(Ferro::Rfd::MessageButtons::OkCancel).show
      done = true
      [result.to_s, closer.value]
    RUBY

    assert_equal "Cancel", result
    assert_operator presses, :>=, 1
  end

  # Escape closes a one-button message as Cancel in both backends. GTK3
  # maps the close to Cancel (src/backend/gtk3/message_dialog.rs:159).
  # GTK4 sets the cancel button to index 1, past the one button, so GTK
  # answers the close with an error, which rfd maps to 1 and then Cancel
  # (src/backend/gtk4.rs:289-293, :323-327, :351-361).
  def test_a_one_button_message_returns_cancel_when_closed
    result, presses = gtk(<<~RUBY)
      done = false
      closer = close_with_escape(-> { done })
      result = Ferro::Rfd::MessageDialog.new.set_title("ferro-rfd").set_description("Close me").show
      done = true
      [result.to_s, closer.value]
    RUBY

    assert_equal "Cancel", result
    assert_operator presses, :>=, 1
  end

  # GTK3's sync dialogs wait forever without a display, so the core suite
  # leaves them to these tests (SYNC_SHOWS_A_DIALOG); GTK4 raises without a
  # display, which the core suite checks.
  if GTK3
    # A sync terminal method uses the dialog up (src/file_dialog.rs:144-201,
    # src/message_dialog.rs:81-84), after it shows a real dialog here.
    def test_a_sync_file_dialog_is_used_up_by_the_call_that_shows_it
      messages, answer = gtk(<<~RUBY)
        done = false
        closer = close_with_escape(-> { done })
        subject = Ferro::Rfd::FileDialog.new.set_title("ferro-rfd used up")
        answer = subject.pick_file
        done = true
        closer.value
        calls = %i[pick_file pick_files pick_folder pick_folders save_file debug]
        messages = calls.map { |call| subject.public_send(call) rescue $!.message }
        setters = [-> { subject.set_title("again") }, -> { subject.add_filter("text", ["txt"]) },
          -> { subject.set_directory("d") }, -> { subject.set_file_name("f") }, -> { subject.dup.debug }]
        [messages + setters.map { |call| call.call rescue $!.message }, answer]
      RUBY

      assert_nil answer
      assert_equal ["Ferro::Rfd::FileDialog consumed by FileDialog#pick_file"], messages.uniq
      assert_equal 11, messages.size
    end

    # A copy made before the terminal call is unused, as rfd's Clone is: it
    # shows its own dialog.
    def test_a_copy_made_first_shows_its_own_sync_file_dialog
      first, second = gtk(<<~RUBY)
        subject = Ferro::Rfd::FileDialog.new.set_title("ferro-rfd copy")
        copy = subject.dup
        answers = [subject, copy].map do |dialog|
          done = false
          closer = close_with_escape(-> { done })
          answer = dialog.save_file
          done = true
          closer.value
          answer
        end
        answers
      RUBY

      assert_nil first
      assert_nil second
    end

    # A frozen dialog is not used up (docs/contributors/design/translation.md,
    # the consumed-value row): it shows its dialog at each call.
    def test_a_frozen_sync_file_dialog_shows_at_each_call
      first, second = gtk(<<~RUBY)
        frozen = Ferro::Rfd::FileDialog.new.set_title("ferro-rfd frozen").freeze
        answers = 2.times.map do
          done = false
          closer = close_with_escape(-> { done })
          answer = frozen.save_file
          done = true
          [answer, closer.value]
        end
        answers
      RUBY

      assert_nil first[0]
      assert_nil second[0]
      assert_operator first[1], :>=, 1
      assert_operator second[1], :>=, 1
    end

    def test_a_sync_message_is_used_up_by_the_call_that_shows_it
      messages = gtk(<<~RUBY)
        done = false
        closer = close_with_escape(-> { done })
        subject = Ferro::Rfd::MessageDialog.new.set_title("ferro-rfd").set_description("Close me")
        subject.show
        done = true
        closer.value
        %i[show debug].map { |call| subject.public_send(call) rescue $!.message }
      RUBY

      assert_equal ["Ferro::Rfd::MessageDialog consumed by MessageDialog#show"], messages.uniq
    end
  end
end
