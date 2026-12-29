# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0 OR MIT
#++

require "test_helper"
require "dependent_extension"

# The events these tests press come from global-hotkey's X11 thread, so
# the file runs on Linux and nowhere else.
return unless HotkeySuite::PLATFORM == :linux

# A process has one channel of hotkey events and one event handler, whichever
# gem's extension reads or sets them: a child registers a hotkey through
# ferro-global_hotkey on the suite's private X server, xdotool presses it
# there, and another gem's extension gets the event.
class TestLinuxEventSharing < Minitest::Test
  include HotkeySuite

  PRELUDE = <<~RUBY.freeze
    require #{DependentExtension.path.dump}
    G = Ferro::GlobalHotkey
    D = FerroGlobalHotkeyDependent
    MANAGER = G::GlobalHotKeyManager.new
    HOTKEY = G::Hotkey::HotKey.from_str("ctrl+alt+shift+F24")
    MANAGER.register(HOTKEY)
    def press
      system("xdotool", "key", "--delay", "100", "ctrl+alt+shift+F24") or raise "xdotool failed"
    end
    # What the block answers once it is true, or after 10 s.
    def wait_for
      deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 10
      sleep 0.05 until (answer = yield) || Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
      answer
    end
  RUBY

  def setup
    require_x_server(press: true)
  end

  # Of the press and the release, the extension reads one and Ruby the
  # other, so both read one channel.
  def test_the_extension_and_ruby_read_one_channel
    (id, theirs, ours), = in_child(PRELUDE + <<~RUBY, XServer.env)
      press
      receiver = G::GlobalHotKeyEvent.receiver
      wait_for { receiver.len == 2 }
      [HOTKEY.id, D.next_event.debug, receiver.recv_timeout(10).debug]
    RUBY

    assert_equal %w[Pressed Released].map { |state| "GlobalHotKeyEvent { id: #{id}, state: #{state} }" }, [theirs, ours]
  end

  # A handler the extension sets first gets the events, and neither the
  # receiver nor a handler Ruby sets later does.
  def test_a_handler_the_extension_set_gets_the_events_and_ruby_none
    (id, kept, handled, called, waiting), = in_child(PRELUDE + <<~RUBY, XServer.env)
      kept = D.handle
      called = Thread::Queue.new
      G::GlobalHotKeyEvent.set_event_handler { |event| called << event }
      press
      wait_for { D.handled == HOTKEY.id }
      sleep 0.3
      [HOTKEY.id, kept, D.handled, called.size, G::GlobalHotKeyEvent.receiver.len]
    RUBY

    assert kept, "global-hotkey ignored the first handler"
    assert_equal [id, 0, 0], [handled, called, waiting]
  end
end
