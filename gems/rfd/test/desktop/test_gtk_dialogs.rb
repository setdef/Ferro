# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"

# Real GTK dialogs, for a build that chose rfd's GTK3 or GTK4 backend at install
# (doc/contributors/design/gems/rfd.md, "The GTK backends"). rfd runs GTK on a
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
    skip "rfd's GTK backends only; this extension was built with #{FEATURES.inspect}" unless
      PLATFORM == :linux && FEATURES.intersect?(%w[gtk3 gtk4])
    skip "no X display" unless ENV["DISPLAY"]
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
end
