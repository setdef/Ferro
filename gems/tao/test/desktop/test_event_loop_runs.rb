# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0
#++

require "test_helper"

# tao's loop, run on the session's display, in a child Ruby: a process
# holds one loop, which run_return runs as often as the caller asks
# (tao 0.38.0 src/platform/run_return.rs:12-49).
class TestEventLoopRuns < Minitest::Test
  include TaoSuite

  # Each scenario runs once, in a child of its own. tao's macOS loop keeps
  # its control flow from one run_return to the next, and passes a later
  # run's block a copy of a sticky ExitWithCode, so a second run in one
  # process exits with the first run's code (tao 0.38.0
  # src/platform_impl/macos/app_state.rs:95-106, :271-281), where tao's
  # docs say each run starts from Poll (src/event_loop.rs:136-140).
  PRELUDE = "include Ferro::Tao\nevent_loop = EventLoop.new\n"

  private def run_scenario(script)
    answer_of(PRELUDE + script)
  end

  # A turn begins with NewEvents and the loop ends with LoopDestroyed. Which
  # cause the first turn has differs: tao's Linux loop starts with the
  # control flow's Poll and queues Init behind it
  # (tao 0.38.0 src/platform_impl/linux/event_loop.rs:1086-1150).
  def test_the_loop_begins_with_new_events_and_ends_with_loop_destroyed
    code, events, flow, target = run_scenario(<<~RUBY)
      events = []
      first_flow = nil
      target_seen = nil
      code = event_loop.run_return do |event, target, control_flow|
        events << event.debug
        first_flow ||= control_flow.debug
        target_seen ||= [target.class.name, target.debug, target.equal?(event_loop)]
        ControlFlow::Exit
      end
      [code, events, first_flow, target_seen]
    RUBY

    assert_equal 0, code
    assert_match(/\ANewEvents\(/, events.first)
    assert_equal "LoopDestroyed", events.last
    assert_equal "Poll", flow
    assert_equal ["Ferro::Tao::EventLoopWindowTarget", "EventLoopWindowTarget { .. }", false], target
  end

  def test_run_return_answers_the_exit_code
    assert_equal [3, "EventLoop { .. }"],
      run_scenario("[event_loop.run_return { ControlFlow::ExitWithCode.new(3) }, event_loop.debug]")
  end

  def test_an_exception_ends_the_loop_and_run_return_raises_it
    message, events = run_scenario(<<~RUBY)
      after = []
      begin
        event_loop.run_return do |event|
          after << event.debug
          raise ArgumentError, "from the block"
        end
      rescue ArgumentError => e
        [e.message, after]
      end
    RUBY

    assert_equal "from the block", message
    assert_equal 1, events.size
  end

  def test_break_leaves_the_loop_with_its_value
    assert_equal "broke", run_scenario("event_loop.run_return { break :broke }.to_s")
  end

  def test_throw_leaves_the_loop_for_its_catch
    assert_equal "caught", run_scenario("catch(:done) { event_loop.run_return { throw :done, :caught } }.to_s")
  end

  # Ruby's exit isn't reached, and run has used the loop up all the same.
  def test_break_leaves_run_with_its_value
    assert_equal ["broke", "Ferro::Tao::EventLoop consumed by EventLoop#run"],
      run_scenario('[event_loop.run { break "broke" }, (event_loop.debug rescue $!.message)]')
  end

  # Ctrl-C, which Ruby gets as SIGINT, raises Interrupt in the main thread,
  # where the loop runs. The loop polls, so nothing else ends it.
  def test_an_interrupt_ends_the_loop
    raised, after = run_scenario(<<~RUBY)
      sent = false
      after = []
      begin
        event_loop.run_return do |event|
          after << event.debug if sent
          if event == Event::MainEventsCleared && !sent
            sent = true
            Thread.new { Process.kill(:INT, Process.pid) }
          end
          ControlFlow::Poll
        end
      rescue Interrupt => e
        [e.class.name, after]
      end
    RUBY

    assert_equal "Interrupt", raised
    refute_includes after, "LoopDestroyed"
  end

  def test_the_block_answers_a_control_flow
    assert_equal "wrong argument type NilClass (expected Ferro::Tao::ControlFlow)",
      run_scenario("begin; event_loop.run_return { nil }; rescue TypeError => e; e.message; end")
  end

  # Runs the loop until a deadline already past resumes it, and leaves the
  # StartCause as resumed. tao checks the deadline before it waits: on Linux tao
  # waits for GTK's next event with no timer for the deadline
  # (tao 0.38.0 src/platform_impl/linux/event_loop.rs:1118-1143, :1186),
  # and a loop with no window gets none.
  RESUMED = <<~RUBY
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) - 0.05
    resumed = nil
    turns = 0
    Ferro::Tao::EventLoop.new.run_return do |event|
      if event in Ferro::Tao::Event::NewEvents[cause]
        turns += 1
        resumed = cause if cause in Ferro::Tao::StartCause::ResumeTimeReached
      end
      next Ferro::Tao::ControlFlow::Exit if resumed || turns > 20

      Ferro::Tao::ControlFlow::WaitUntil.new(deadline)
    end
  RUBY

  def test_wait_until_resumes_once_its_instant_has_passed
    answer = answer_of(<<~RUBY)
      #{RESUMED}
      resumed && [resumed.class.name, (resumed.requested_resume - deadline).abs < 0.01, resumed.start >= deadline]
    RUBY

    assert_equal ["Ferro::Tao::StartCause::ResumeTimeReached", true, true], answer
  end

  # A value that only tao builds is frozen with all it holds, and Marshal copies
  # what Ruby reads of it.
  def test_a_start_cause_with_times_is_shareable_and_marshal_copies_what_it_shows
    shareable, copied = answer_of(<<~RUBY)
      #{RESUMED}
      copy = Marshal.load(Marshal.dump(resumed))
      ractor = Ractor.new(resumed) { |cause| Marshal.load(Marshal.dump(cause)) == cause }
      [
        [Ractor.shareable?(resumed), ractor.value],
        [copy == resumed, copy.debug == resumed.debug, copy.deconstruct_keys(nil) == resumed.deconstruct_keys(nil)],
      ]
    RUBY

    assert_equal [true, true], shareable
    assert_equal [true] * 3, copied
  end

  # Without the hand-off, Ruby's timer lets the worker in about ten times
  # a second; with it, the worker runs once each turn of the loop.
  def test_other_threads_run_while_the_loop_polls
    count, turns = run_scenario(<<~RUBY)
      count = 0
      worker = Thread.new { loop { count += 1; Thread.pass } }
      turns = 0
      stop = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 1
      event_loop.run_return do |event|
        turns += 1 if event == Event::RedrawEventsCleared
        done = count >= 100 || Process.clock_gettime(Process::CLOCK_MONOTONIC) > stop
        done ? ControlFlow::Exit : ControlFlow::Poll
      end
      worker.kill
      [count, turns]
    RUBY

    assert_operator count, :>=, 100, "the worker ran #{count} times in #{turns} turns of the loop"
  end

  def test_the_loop_refuses_to_run_inside_itself
    assert_equal ["RuntimeError", "can't use Ferro::Tao::EventLoop while it runs"], run_scenario(<<~RUBY)
      begin
        event_loop.run_return { event_loop.run_return { ControlFlow::Exit } }
      rescue RuntimeError => e
        [e.class.name, e.message]
      end
    RUBY
  end

  def test_the_loop_belongs_to_the_thread_that_built_it
    assert_equal ["ThreadError", "Ferro::Tao::EventLoop belongs to the thread that built its event loop"],
      run_scenario("Thread.new { event_loop.run_return { ControlFlow::Exit } rescue [$!.class.name, $!.message] }.value")
  end

  # tao's run is run_return and then the end of the process, with the
  # exit code (tao 0.38.0 src/platform_impl/macos/event_loop.rs:196-202);
  # Ruby's exit runs at_exit, as Rust's exit flushes its own output.
  def test_run_ends_the_process_with_the_exit_code
    answer, messages, status = in_child(<<~RUBY)
      at_exit { $stderr.print "at_exit ran" }
      Ferro::Tao::EventLoop.new.run { Ferro::Tao::ControlFlow::ExitWithCode.new(7) }
      :unreachable
    RUBY

    assert_nil answer
    assert_equal 7, status.exitstatus
    assert_includes messages, "at_exit ran"
  end
end
