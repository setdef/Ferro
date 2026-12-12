# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0
#++

require "test_helper"

# Keys pressed on the session's display, as tao's loop hands them over, in
# a child Ruby, since a process holds one loop.
class TestKeyboardRuns < Minitest::Test
  include TaoSuite

  # tao's Linux loop starts a thread that asks the X server for every raw
  # key event on the display and hands each to the loop as
  # DeviceEvent::Key (tao 0.38.0 src/platform_impl/linux/device.rs:13-65),
  # so a key xdotool presses reaches a loop with no window. The thread
  # starts with the loop, so xdotool waits half a second for it.
  def test_a_key_pressed_on_the_display_reaches_the_loop_as_a_device_event
    skip "only tao's Linux loop reports a key pressed anywhere on the display" unless PLATFORM == :linux

    keys = answer_of(<<~RUBY)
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
