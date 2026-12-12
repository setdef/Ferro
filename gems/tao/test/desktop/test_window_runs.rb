# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0
#++

require "test_helper"

# A window on the session's display, opened and closed by tao's loop in a
# child Ruby, as test_event_loop_runs.rb runs each loop.
class TestWindowRuns < Minitest::Test
  include TaoSuite

  PRELUDE = <<~RUBY
    include Ferro::Tao
    event_loop = EventLoop.new
    builder = WindowBuilder.new.with_title("ferro-tao").with_inner_size(Dpi::LogicalSize.new(320.0, 240.0))
  RUBY

  private def run_scenario(script)
    answer_of(PRELUDE + script)
  end

  # tao fires Destroyed only for a window that is dropped (tao 0.38.0
  # src/event.rs:326-332), and the drop runs tao's Drop on this thread.
  def test_a_window_opens_its_events_reach_the_block_and_dropping_it_closes_it
    events, id_matches, title, after = run_scenario(<<~RUBY)
      window = builder.build(event_loop)
      id = window.id
      events = []
      id_matches = true
      turns = 0
      stop = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 10
      event_loop.run_return do |event|
        case event
        in Event::WindowEvent(window_id:, event: window_event)
          id_matches &&= window_id == id
          events << window_event.debug
        in Event::RedrawEventsCleared
          turns += 1
          window.drop if turns == 5
        else
        end
        done = events.include?("Destroyed") || Process.clock_gettime(Process::CLOCK_MONOTONIC) > stop
        done ? ControlFlow::Exit : ControlFlow::Poll
      end
      after = begin; window.title; rescue IOError => e; e.message; end
      [events, id_matches, nil, after]
    RUBY

    assert_includes events, "Destroyed"
    assert id_matches, "an event named another window"
    assert_nil title
    assert_equal "Ferro::Tao::Window was dropped", after
  end

  # On Linux tao hands set_title and set_visible to its loop, which
  # changes the window on a later turn (tao 0.38.0
  # src/platform_impl/linux/window.rs:557-581), so each scenario waits for
  # the change in the loop.
  def test_a_window_answers_what_it_was_built_with
    title, retitled, size, visible, debug, redraw = run_scenario(<<~RUBY)
      window = builder.build(event_loop)
      title = window.title
      redraw = window.request_redraw
      window.set_title("retitled")
      stop = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 10
      event_loop.run_return do
        done = window.title == "retitled" || Process.clock_gettime(Process::CLOCK_MONOTONIC) > stop
        done ? ControlFlow::Exit : ControlFlow::Poll
      end
      [title, window.title, window.inner_size.width.positive?, window.is_visible, window.debug, redraw]
    RUBY

    assert_equal ["ferro-tao", "retitled", true, true, "Window { .. }", nil], [title, retitled, size, visible, debug, redraw]
  end

  def test_set_visible_hides_and_shows_the_window
    assert_equal [false, true], run_scenario(<<~RUBY)
      window = builder.build(event_loop)
      seen = []
      stop = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 10
      window.set_visible(false)
      event_loop.run_return do
        if seen.empty? && !window.is_visible
          seen << false
          window.set_visible(true)
        elsif seen.size == 1 && window.is_visible
          seen << true
        end
        seen.size == 2 || Process.clock_gettime(Process::CLOCK_MONOTONIC) > stop ? ControlFlow::Exit : ControlFlow::Poll
      end
      seen
    RUBY
  end

  def test_the_block_of_build_is_the_windows_scope
    inside, after, answer = run_scenario(<<~RUBY)
      kept = nil
      answer = builder.build(event_loop) { |window| kept = window; [window.title, window.scale_factor.positive?] }
      after = begin; kept.title; rescue IOError => e; e.message; end
      [answer, after, Window.new(event_loop) { :answered }]
    RUBY

    assert_equal ["ferro-tao", true], inside
    assert_equal "Ferro::Tao::Window was dropped", after
    assert_equal "answered", answer
  end

  def test_a_window_belongs_to_the_thread_that_built_it
    assert_equal "ThreadError", run_scenario(<<~RUBY)
      window = builder.build(event_loop)
      Thread.new { window.title rescue $!.class.name }.value
    RUBY
  end

  def test_a_window_is_not_clone
    assert_equal "TypeError", run_scenario("begin; builder.build(event_loop).dup; rescue TypeError => e; e.class.name; end")
  end

  # The collector's free of a window drops it at the next turn of the loop,
  # never inside the collector (ext/ferro_tao/src/window.rs). tao's Linux
  # loop connects a window's Destroyed on its first turns
  # (src/platform_impl/linux/event_loop.rs:677-688), so the windows are
  # let go after five. They are hidden: on macOS twenty windows that show
  # held the loop's first turn past ten seconds.
  def test_a_window_the_collector_frees_closes_at_the_next_turn
    assert run_scenario(<<~RUBY)
      hidden = builder.with_visible(false)
      held = Array.new(20) { hidden.build(event_loop) }
      ids = held.map(&:id)
      destroyed = []
      turns = 0
      stop = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 10
      event_loop.run_return do |event|
        destroyed << event.window_id if event in Event::WindowEvent(event: WindowEvent::Destroyed)
        if event == Event::RedrawEventsCleared && (turns += 1) == 5
          held.clear
          GC.start
        end
        done = !destroyed.empty? || Process.clock_gettime(Process::CLOCK_MONOTONIC) > stop
        done ? ControlFlow::Exit : ControlFlow::Poll
      end
      !destroyed.empty? && destroyed.all? { |id| ids.include?(id) }
    RUBY
  end
end
