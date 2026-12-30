# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0
#++

require "test_helper"

# ControlFlow, StartCause, and Event, as tao defines them
# (tao 0.38.0 src/event_loop.rs:143-185, src/event.rs:52-307).
class TestValues < Minitest::Test
  include TaoSuite

  ControlFlow = Ferro::Tao::ControlFlow
  StartCause = Ferro::Tao::StartCause
  Event = Ferro::Tao::Event
  DeviceId = Ferro::Tao::DeviceId
  DeviceEvent = Ferro::Tao::DeviceEvent
  ElementState = Ferro::Tao::ElementState
  MouseScrollDelta = Ferro::Tao::MouseScrollDelta
  Native = Ferro::Tao.const_get(:Native)

  # What tao hands the loop for a device event, as the native layer gives
  # it (ext/ferro_tao_dylib/src/raw.rs, device_event).
  private def device_event(name, first: 0.0, second: 0.0, number: 0, state: nil, text: nil, key: nil,
    debug: name.to_s, delta: nil
  )
    DeviceEvent.__send__(:from_native, [name, first, second, number, state, text, key, debug, delta])
  end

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

  # tao's DeviceId derives Copy, PartialEq, Eq, Ord, Hash, and Debug, and
  # dummy answers one that always equals itself (tao 0.38.0
  # src/event.rs:702-716); its field is a platform's
  # (src/platform_impl/windows/mod.rs:65-72, linux/mod.rs:83-90,
  # macos/mod.rs:41-48).
  def test_a_dummy_device_id_equals_itself
    id = DeviceId.dummy
    other = DeviceId.dummy

    assert_equal id, other
    assert id.eql?(other)
    assert_equal id.hash, other.hash
    assert_equal 0, id <=> other
    assert_nil id <=> 1
    refute_equal id, 1
    assert_equal((PLATFORM == :macos) ? "DeviceId(DeviceId)" : "DeviceId(DeviceId(0))", id.debug)
    assert_predicate id, :frozen?
    assert_same id, id.dup
    assert_same id, id.clone
    assert_raises(ArgumentError) { id.clone(freeze: false) }
  end

  # Ord::max answers the other value on a tie, and Ord::min the receiver.
  def test_device_id_max_and_min_follow_ord
    id = DeviceId.dummy
    other = DeviceId.dummy

    assert_same other, id.max(other)
    assert_same id, id.min(other)
    error = assert_raises(TypeError) { id.max(1) }
    assert_equal "wrong argument type Integer (expected Ferro::Tao::DeviceId)", error.message
    assert_raises(TypeError) { id.min(nil) }
  end

  def test_element_state_is_copy_with_taos_debug_text
    assert_equal "Pressed", ElementState::Pressed.debug
    assert_equal "Released", ElementState::Released.debug
    assert_same ElementState::Pressed, ElementState::Pressed.dup
    assert_same ElementState::Pressed, ElementState::Pressed.clone
    assert_raises(ArgumentError) { ElementState::Pressed.clone(freeze: false) }
    assert_raises(ArgumentError) { ElementState.__send__(:from_native, :Held) }
  end

  # tao's DeviceEvent (tao 0.38.0 src/event.rs:718-770).
  def test_device_events_hold_what_tao_gives_them
    assert_same DeviceEvent::Added, device_event(:Added)
    assert_same DeviceEvent::Removed, device_event(:Removed)
    assert_equal "Removed", DeviceEvent::Removed.debug

    motion = device_event(:MouseMotion, first: 1.5, second: -2.0, debug: "MouseMotion { delta: (1.5, -2.0) }")
    assert_equal [1.5, -2.0], motion.delta
    refute_predicate motion.delta, :frozen?
    refute_same motion.delta, motion.delta
    assert_equal "MouseMotion { delta: (1.5, -2.0) }", motion.debug

    axis = device_event(:Motion, first: 3.0, number: 1)
    assert_equal [1, 3.0], [axis.axis, axis.value]

    button = device_event(:Button, number: 2, state: :Released)
    assert_equal [2, ElementState::Released], [button.button, button.state]
    case button
    in DeviceEvent::Button(state: ElementState::Released, button:) then assert_equal 2, button
    end

    text = device_event(:Text, text: "é")
    assert_equal "é", text.codepoint
    assert_equal({ codepoint: "é" }, text.deconstruct_keys([:codepoint]))
    assert_kind_of DeviceEvent, text
    assert_predicate text, :frozen?

    key = device_event(:Key, key: [[:Unidentified, [:Gtk, 9]], :Released])
    assert_equal "Key(RawKeyEvent { physical_key: Unidentified(Gtk(9)), state: Released })", key.debug
    case key
    in DeviceEvent::Key[Ferro::Tao::RawKeyEvent[Ferro::Tao::KeyCode::Unidentified[Ferro::Tao::NativeKeyCode::Gtk[code]], _]]
      assert_equal 9, code
    end

    wheel = device_event(:MouseWheel, delta: [:LineDelta, 0.0, 1.0], debug: "MouseWheel { delta: LineDelta(0.0, 1.0) }")
    assert_equal Ferro::Tao::MouseScrollDelta::LineDelta.new(0.0, 1.0), wheel.delta
    assert_equal "MouseWheel { delta: LineDelta(0.0, 1.0) }", wheel.debug
    pixels = device_event(:MouseWheel, delta: [:PixelDelta, 2.0, -3.5])
    assert_equal Ferro::Tao::Dpi::PhysicalPosition.new(2.0, -3.5), pixels.delta.to_a.first

    assert_raises(ArgumentError) { device_event(:Key) }
    assert_raises(ArgumentError) { device_event(:MouseWheel) }
    assert_raises(ArgumentError) { device_event(:MouseWheel, delta: [:PageDelta, 0.0, 0.0]) }
  end

  # tao 0.38.0 src/event.rs:1005-1023: Copy and PartialEq, an f32 pair or
  # a PhysicalPosition<f64>, and variants a caller builds.
  def test_a_mouse_scroll_delta_holds_f32_lines_or_f64_pixels
    lines = MouseScrollDelta::LineDelta.new(0.1, -1.0)

    assert_equal [0.10000000149011612, -1.0], lines.to_a
    assert_equal "LineDelta(0.1, -1.0)", lines.debug
    assert_equal lines, MouseScrollDelta::LineDelta.new(0.1, -1.0)
    refute lines.eql?(MouseScrollDelta::LineDelta.new(0.1, -1.0))
    assert_same lines, lines.dup
    assert_same lines, lines.clone
    assert_raises(ArgumentError) { lines.clone(freeze: false) }
    assert_equal Float::INFINITY, MouseScrollDelta::LineDelta.new(1e40, 0.0).to_a.first
    error = assert_raises(TypeError) { MouseScrollDelta::LineDelta.new(1, 0.0) }
    assert_equal "wrong argument type Integer (expected Float)", error.message
    case lines
    in MouseScrollDelta::LineDelta[_, y] then assert_equal(-1.0, y)
    end

    position = Ferro::Tao::Dpi::PhysicalPosition.new(0.0, 12.5)
    pixels = MouseScrollDelta::PixelDelta.new(position)
    assert_equal "PixelDelta(PhysicalPosition { x: 0.0, y: 12.5 })", pixels.debug
    assert_equal [position], pixels.deconstruct
    refute_equal pixels, lines
    assert_kind_of MouseScrollDelta, pixels
    assert_predicate pixels, :frozen?
    assert_raises(TypeError) { MouseScrollDelta::PixelDelta.new(Ferro::Tao::Dpi::PhysicalPosition.new(0, 12)) }
    assert_raises(TypeError) { MouseScrollDelta::PixelDelta.new([0.0, 12.5]) }
  end

  # tao 0.38.0 src/event.rs:764: a tuple variant that is not
  # #[non_exhaustive], so a caller builds one, and tao derives PartialEq
  # for DeviceEvent and no Hash.
  def test_a_key_device_event_holds_a_raw_key_event
    raw = Ferro::Tao::RawKeyEvent.new(Ferro::Tao::KeyCode::KeyA, ElementState::Pressed)
    key = DeviceEvent::Key.new(raw)

    assert_equal [raw], key.deconstruct
    assert_equal [raw], key.to_a
    assert_equal key, DeviceEvent::Key.new(raw.with)
    refute_equal key, DeviceEvent::Key.new(raw.with(state: ElementState::Released))
    refute key.eql?(DeviceEvent::Key.new(raw))
    assert_predicate key, :frozen?
    assert_kind_of DeviceEvent, key
    assert_equal key, device_event(:Key, key: [:KeyA, :Pressed])
    assert_raises(TypeError) { DeviceEvent::Key.new(Ferro::Tao::KeyCode::KeyA) }
  end

  # tao derives PartialEq for DeviceEvent and no Hash.
  def test_device_events_compare_by_variant_and_fields
    assert_equal device_event(:Motion, first: 3.0, number: 1), device_event(:Motion, first: 3.0, number: 1)
    refute_equal device_event(:Motion, first: 3.0, number: 1), device_event(:Motion, first: 3.0, number: 2)
    refute_equal device_event(:Motion), device_event(:MouseMotion)
    refute device_event(:Text, text: "a").eql?(device_event(:Text, text: "a"))
  end

  def test_an_event_carries_a_device_event_with_its_device
    native_id = Native.device_id_dummy
    debug = "DeviceEvent { device_id: DeviceId(DeviceId(0)), event: Added }"
    event = Event.__send__(:from_native, [:DeviceEvent, nil, false, [native_id, [:Added, 0.0, 0.0, 0, nil, nil, "Added"], debug]])

    assert_instance_of Event::DeviceEvent, event
    assert_equal DeviceId.dummy, event.device_id
    assert_same DeviceEvent::Added, event.event
    assert_equal debug, event.debug
    assert_equal event, event.dup
    case event
    in Event::DeviceEvent(event: DeviceEvent::Added) then pass
    end
    assert_equal [:event], event.deconstruct_keys([:event]).keys
    assert_raises(ArgumentError) { Event.__send__(:from_native, [:DeviceEvent, nil, false, nil]) }
  end

  # tao marks these #[non_exhaustive], so no code outside tao can build one
  # (tao 0.38.0 src/event.rs:70-75, :718-770), and DeviceId's field is
  # private to tao.
  def test_only_tao_builds_a_device_event
    assert_raises(NoMethodError) { Event::DeviceEvent.new(DeviceId.dummy, DeviceEvent::Added, "") }
    [DeviceEvent::MouseMotion, DeviceEvent::Motion, DeviceEvent::Button, DeviceEvent::Text].each do |variant|
      assert_raises(NoMethodError) { variant.new({}, "") }
    end
    assert_raises(NoMethodError) { DeviceId.new(nil) }
  end
end
