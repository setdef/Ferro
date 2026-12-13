# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0
#++

require "test_helper"

# Keys pressed on an X display, as tao's loop hands them over, in a child
# Ruby, since a process holds one loop.
class TestKeyboardRuns < Minitest::Test
  include TaoSuite

  # When GTK connects to an X server, tao's Linux loop starts a thread that
  # asks it for every raw key event on the display and hands each to the
  # loop as DeviceEvent::Key (tao 0.38.0
  # src/platform_impl/linux/event_loop.rs:260-285, device.rs:13-65); on
  # Wayland it starts none. So the child runs on the suite's own X server,
  # where a key xdotool presses reaches a loop with no window, whichever
  # display server the session runs. The thread starts with the loop, so
  # xdotool waits half a second for it.
  def test_a_key_pressed_on_the_x_display_reaches_the_loop_as_a_device_event
    keys = answer_of(<<~RUBY, x_server_env)
      include Ferro::Tao
      event_loop = EventLoop.new
      start = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      keys = []
      typist = nil
      event_loop.run_return do |event|
        now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        typist ||= Process.spawn("xdotool", "key", "a") if now > start + 0.5
        case event
        in Event::DeviceEvent(event: DeviceEvent::Key[RawKeyEvent => key]) then keys << key.debug
        else nil
        end
        keys.size >= 2 || now > start + 10 ? ControlFlow::Exit : ControlFlow::Poll
      end
      Process.wait(typist) if typist
      keys
    RUBY

    assert_equal [
      "RawKeyEvent { physical_key: KeyA, state: Pressed }",
      "RawKeyEvent { physical_key: KeyA, state: Released }",
    ], keys
  end
end
