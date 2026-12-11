# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0
#++

require "test_helper"

# What EventLoop refuses before it reaches the session's display.
class TestEventLoop < Minitest::Test
  include TaoSuite

  # tao builds an event loop only on the main thread: on macOS the gem
  # refuses another before tao registers its run loop observers, and on
  # Linux and Windows tao's own test is the first thing it does
  # (tao 0.38.0 src/platform_impl/macos/event_loop.rs:161-168,
  # src/platform_impl/linux/event_loop.rs:211-214,
  # src/platform_impl/windows/event_loop.rs:172-182).
  def test_an_event_loop_off_the_main_thread_raises_thread_error_with_taos_words
    error = answer_of(<<~RUBY)
      Thread.new { Ferro::Tao::EventLoop.new rescue [$!.class.name, $!.message] }.value
    RUBY

    assert_equal "ThreadError", error[0]
    expected = (PLATFORM == :macos) ? "on macOS, `EventLoop` must be created on the main thread!" : "Initializing the event loop outside of the main thread"
    assert_includes error[1], expected
  end

  # tao starts GTK, which panics without a display (tao 0.38.0
  # src/platform_impl/linux/event_loop.rs:215-222), and the gem raises
  # that panic as its base Error. The child has no display to touch.
  def test_an_event_loop_without_a_display_raises_taos_panic_on_linux
    skip "Linux only; GTK is tao's backend there" unless PLATFORM == :linux

    error = answer_of(<<~RUBY)
      ENV.delete("DISPLAY")
      ENV.delete("WAYLAND_DISPLAY")
      begin
        Ferro::Tao::EventLoop.new
      rescue Ferro::Tao::Error => e
        [e.class.name, e.message]
      end
    RUBY

    assert_equal "Ferro::Tao::Error", error[0]
    assert_match(/\Atao panicked: Failed to initialize gtk backend!/, error[1])
  end

  def test_running_needs_a_block
    loop = Ferro::Tao::EventLoop.allocate

    assert_raises(ArgumentError) { loop.run_return }
    assert_raises(ArgumentError) { loop.run }
  end

  def test_an_event_loop_is_not_clone
    assert_raises(TypeError) { Ferro::Tao::EventLoop.allocate.dup }
  end

  def test_a_builder_is_its_own_default
    assert_kind_of Ferro::Tao::EventLoopBuilder, Ferro::Tao::EventLoopBuilder.default
  end
end
