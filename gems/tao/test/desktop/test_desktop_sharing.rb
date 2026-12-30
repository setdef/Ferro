# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0
#++

require "test_helper"
require "through_another_gem"
require_relative "test_event_loop_runs"
require_relative "test_macos_events"

# The gem's tests of a loop on the session's display, run again through
# another gem's extension (ThroughAnotherGem).

class TestEventLoopRunsThroughAnotherGem < TestEventLoopRuns
  include ThroughAnotherGem
end

if defined?(TestMacosEvents)
  class TestMacosEventsThroughAnotherGem < TestMacosEvents
    include ThroughAnotherGem
  end
end

# What a loop is to two gems in one process: tao's one loop, whichever of them
# made it, with its proxy and its events, and a handler written in Rust.
class TestLoopBetweenGems < Minitest::Test
  include TaoSuite

  # What +script+ answers in a child that has loaded the fixture's gem.
  private def with_dependent(script)
    answer_of("require #{DependentExtension.loader.dump}\ninclude Ferro::Tao\nD = FerroTaoDependent\n#{script}")
  end

  # The type record of the native loop is the library's
  # (docs/contributors/adr/010.md), so each gem runs the other's.
  def test_a_loop_that_either_gem_made_is_one_the_other_runs
    ran = [
      "D.run_return(EventLoop.new, -> (*) { ControlFlow::ExitWithCode.new(3) })",
      "D.event_loop_new.run_return { ControlFlow::ExitWithCode.new(3) }",
].map { |script| with_dependent(script) }

    assert_equal [3, 3], ran
  end

  # The thread that built a loop is known to the one table of the library's.
  def test_the_other_gem_refuses_another_thread_as_ferro_tao_does
    refusal = with_dependent(<<~RUBY)
      event_loop = EventLoop.new
      Thread.new { D.run_return(event_loop, -> (*) { ControlFlow::Exit }) rescue [$!.class.name, $!.message] }.value
    RUBY

    assert_equal ["ThreadError", "Ferro::Tao::EventLoop belongs to the thread that built its event loop"], refusal
  end

  def test_the_other_gem_refuses_a_loop_that_runs_or_is_used_up
    running, consumed = with_dependent(<<~RUBY)
      event_loop = EventLoop.new
      refused = -> { D.run_return(event_loop, -> (*) { ControlFlow::Exit }) rescue [$!.class.name, $!.message] }
      running = nil
      begin
        event_loop.run do
          running ||= refused.call
          ControlFlow::Exit
        end
      rescue SystemExit
        [running, refused.call]
      end
    RUBY

    assert_equal ["RuntimeError", "can't use Ferro::Tao::EventLoop while it runs"], running
    assert_equal ["IOError", "Ferro::Tao::EventLoop consumed by EventLoop#run"], consumed
  end

  # tao says that it supports one loop, and has no refusal of its own for a
  # second (tao 0.38.0 src/event_loop.rs:69-72), so what a second one does is
  # tao's answer on each system, and the same whichever gem asks.
  def test_a_second_loop_is_answered_as_tao_answers_it
    second = -> (maker) do
      with_dependent(<<~RUBY)
        first = EventLoop.new
        begin
          #{maker}.debug
        rescue Exception => e
          [e.class.name, e.message]
        end
      RUBY
    end

    assert_equal second.call("EventLoop.new"), second.call("D.event_loop_new")
  end

  # The other gem's Rust makes a proxy of ferro-tao's loop, sends the user
  # event from a thread of its own, and handles the events itself. The loop
  # waits, so nothing but the proxy's event ends it.
  def test_the_other_gems_rust_wakes_and_runs_the_loop
    code, events = with_dependent("D.run_until_woken(EventLoop.new)")

    assert_equal 5, code
    assert_match(/\ANewEvents\(/, events.first)
    assert_includes events, "UserEvent(())"
    assert_equal "LoopDestroyed", events.last
  end

  def test_the_other_gems_rust_ends_the_process_with_the_loop
    answer, messages, status = in_child(<<~RUBY)
      require #{DependentExtension.loader.dump}
      at_exit { $stderr.print "at_exit ran" }
      FerroTaoDependent.run_to_exit(Ferro::Tao::EventLoop.new, 7)
      :unreachable
    RUBY

    assert_nil answer
    assert_equal 7, status.exitstatus
    assert_includes messages, "at_exit ran"
  end

  def test_a_failure_of_the_other_gems_handler_ends_the_loop_and_is_raised
    failures = [false, true].map do |panics|
      with_dependent("D.run_failing(EventLoop.new, #{panics}) rescue [$!.class.name, $!.message]")
    end

    assert_equal [
      ["ArgumentError", "from the handler"],
      ["Ferro::Tao::Error", "tao panicked: from the handler"],
    ], failures
  end

  # A start cause with times is one that only tao builds, so it crosses by
  # tao's value: with the same times and the same text, where a time built
  # again from Ruby's number would have another.
  def test_a_value_that_only_tao_builds_crosses_whole
    texts, same, times = with_dependent(<<~RUBY)
      #{TestEventLoopRuns::RESUMED}
      text, back = D.pass("StartCause", resumed)
      event_text, event_back = D.pass("Event", Event::NewEvents.new(resumed))
      [
        [text, back.debug, event_text],
        [back.class == resumed.class, event_back.to_a.first.debug == text, D.pass("StartCause", back).first == text],
        [back.start - resumed.start, back.requested_resume - resumed.requested_resume],
      ]
    RUBY

    assert_match(/\AResumeTimeReached \{ start: /, texts.first)
    assert_equal [texts.first, texts.first, "NewEvents(#{texts.first})"], texts
    assert_equal [true] * 3, same
    times.each { |apart| assert_in_delta 0, apart, 0.01 }
  end

  def test_a_marshal_copy_of_a_value_that_only_tao_builds_is_refused
    message = with_dependent(<<~RUBY)
      #{TestEventLoopRuns::RESUMED}
      D.pass("StartCause", Marshal.load(Marshal.dump(resumed))) rescue [$!.class.name, $!.message]
    RUBY

    assert_equal [
      "TypeError",
      "this Ferro::Tao::StartCause::ResumeTimeReached has no value of tao's: only tao makes one, " \
        "and a copy that Marshal made leaves it out",
], message
  end
end
