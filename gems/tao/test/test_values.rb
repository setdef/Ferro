# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0
#++

require "test_helper"

# ControlFlow, StartCause, and Event, as tao defines them
# (tao 0.38.0 src/event_loop.rs:143-185, src/event.rs:52-307).
class TestValues < Minitest::Test
  ControlFlow = Ferro::Tao::ControlFlow
  StartCause = Ferro::Tao::StartCause
  Event = Ferro::Tao::Event

  def test_control_flows_compare_by_variant_and_field
    assert_equal ControlFlow::ExitWithCode.new(0), ControlFlow::Exit
    assert_equal ControlFlow::WaitUntil.new(2.5), ControlFlow::WaitUntil.new(2.5)
    refute_equal ControlFlow::ExitWithCode.new(1), ControlFlow::Exit
    refute_equal ControlFlow::Poll, ControlFlow::Wait
    refute ControlFlow::ExitWithCode.new(0).eql?(ControlFlow::Exit)
  end

  def test_every_control_flow_is_a_control_flow_and_poll_is_the_default
    [ControlFlow::Poll, ControlFlow::Wait, ControlFlow::WaitUntil.new(1), ControlFlow::Exit].each do |flow|
      assert_kind_of ControlFlow, flow
      assert_predicate flow, :frozen?
    end
    assert_same ControlFlow::Poll, ControlFlow.default
  end

  def test_a_control_flow_is_copy
    assert_same ControlFlow::Exit, ControlFlow::Exit.dup
    assert_same ControlFlow::Exit, ControlFlow::Exit.clone
    assert_raises(ArgumentError) { ControlFlow::Exit.clone(freeze: false) }
  end

  def test_a_control_flow_matches_as_rusts_pattern_does
    case ControlFlow::ExitWithCode.new(3)
    in ControlFlow::ExitWithCode[code] then assert_equal 3, code
    end
  end

  def test_debug_is_taos_text
    assert_equal "Poll", ControlFlow::Poll.debug
    assert_equal "Wait", ControlFlow::Wait.debug
    assert_equal "ExitWithCode(3)", ControlFlow::ExitWithCode.new(3).debug
    assert_match(/\AWaitUntil\(Instant \{ .+ \}\)\z/, ControlFlow::WaitUntil.new(1).debug)
    assert_equal "NewEvents(Init)", Event::NewEvents.new(StartCause::Init).debug
    assert_equal "UserEvent(())", Event::UserEvent.new(nil).debug
    assert_equal "LoopDestroyed", Event::LoopDestroyed.debug
  end

  def test_an_exit_code_is_an_i32
    assert_raises(TypeError) { ControlFlow::ExitWithCode.new("1") }
    error = assert_raises(RangeError) { ControlFlow::ExitWithCode.new(2 ** 31) }
    assert_equal "integer 2147483648 too big to convert to 'int'", error.message
    assert_equal ControlFlow::ExitWithCode.new(-(2 ** 31)), ControlFlow::ExitWithCode.new(-(2 ** 31))
  end

  def test_an_instant_is_a_number_of_seconds
    error = assert_raises(TypeError) { ControlFlow::WaitUntil.new("soon") }
    assert_equal "no implicit conversion of String into Float", error.message
  end

  def test_an_event_holds_what_tao_gives_it
    assert_equal Event::NewEvents.new(StartCause::Init), Event::NewEvents.new(StartCause::Init)
    refute_equal Event::NewEvents.new(StartCause::Init), Event::NewEvents.new(StartCause::Poll)
    assert_raises(TypeError) { Event::NewEvents.new(:Init) }
    assert_raises(TypeError) { Event::UserEvent.new(1) }
    case Event::NewEvents.new(StartCause::Poll)
    in Event::NewEvents[StartCause::Poll] then pass
    end
  end

  # tao marks these variants #[non_exhaustive], so no code outside tao can
  # build one (tao 0.38.0 src/event.rs:131-139, :281-307).
  def test_only_tao_builds_a_variant_it_marks_non_exhaustive
    assert_raises(NoMethodError) { StartCause::WaitCancelled.new(1.0, nil, "") }
    assert_raises(NoMethodError) { StartCause::ResumeTimeReached.new(1.0, 2.0, "") }
    assert_raises(NoMethodError) { Event::Reopen.new(true) }
  end
end
