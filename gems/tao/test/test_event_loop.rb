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

  # What building a loop answers where the session has no display, by
  # platform. tao starts GTK on Linux, which panics without one (tao 0.38.0
  # src/platform_impl/linux/event_loop.rs:215-222), and the gem raises that
  # panic as its base Error. macOS and Windows have no display variable to
  # lose, and tao builds the loop on the main thread there as it does
  # anywhere (src/platform_impl/macos/event_loop.rs:161-168,
  # src/platform_impl/windows/event_loop.rs:172-182), so the child builds
  # one. The loop only comes to exist, and is never run.
  WITHOUT_A_DISPLAY = {
    linux: ["Ferro::Tao::Error", /\Atao panicked: Failed to initialize gtk backend!/],
    macos: ["built", nil],
    windows: ["built", nil],
  }.freeze

  def test_an_event_loop_without_a_display_is_built_or_refused_as_taos_backend_does
    answer = answer_of(<<~RUBY)
      ENV.delete("DISPLAY")
      ENV.delete("WAYLAND_DISPLAY")
      begin
        Ferro::Tao::EventLoop.new
        ["built", nil]
      rescue Ferro::Tao::Error => e
        [e.class.name, e.message]
      end
    RUBY

    expected_class, expected_message = WITHOUT_A_DISPLAY.fetch(PLATFORM)
    assert_equal expected_class, answer[0]
    assert_match(expected_message, answer[1].to_s) if expected_message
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
