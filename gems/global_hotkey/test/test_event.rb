# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0 OR MIT
#++

require "test_helper"

# HotKeyState and GlobalHotKeyEvent, the values an event carries.
class TestEvent < Minitest::Test
  include HotkeySuite

  State = GlobalHotkey::HotKeyState
  Event = GlobalHotkey::GlobalHotKeyEvent

  def test_states_order_as_global_hotkey_declares_them
    assert_operator State::Pressed, :<, State::Released
    assert_nil State::Pressed <=> :Pressed
    assert_raises(NoMethodError) { State.new(:Pressed, 0) }
  end

  # global-hotkey derives Debug for HotKeyState and GlobalHotKeyEvent
  # (src/lib.rs:63, :74); Rust formats both. inspect stays Ruby's.
  def test_debug_is_global_hotkeys_derived_debug
    assert_equal "Released", State::Released.debug
    assert_equal "GlobalHotKeyEvent { id: 7, state: Pressed }", Event.new(id: 7, state: State::Pressed).debug
    assert_match(/\A#<Ferro::GlobalHotkey::HotKeyState:0x\h+ @name=:Released, @index=1>\z/, State::Released.inspect)
    assert_match(/\A#<data Ferro::GlobalHotkey::GlobalHotKeyEvent id=7, state=#<Ferro/, Event.new(id: 7, state: State::Pressed).inspect)
  end

  # global-hotkey's GlobalHotKeyEvent has two public fields, an id: u32 and
  # a state: HotKeyState (src/lib.rs:76-81), so a literal of other types
  # does not compile: new and with raise at the call that takes them.
  def test_new_and_with_check_their_fields
    event = Event.new(id: 7, state: State::Pressed)

    [:Pressed, nil, 1, "Pressed"].each do |state|
      assert_raises(TypeError, "state #{state.inspect}") { Event.new(id: 7, state:) }
      assert_raises(TypeError) { Event.new(7, state) }
      assert_raises(TypeError) { event.with(state:) }
    end
    ["x", 1.5, nil, Rational(7), false].each do |id|
      assert_raises(TypeError, "id #{id.inspect}") { Event.new(id:, state: State::Pressed) }
      assert_raises(TypeError) { Event.new(id, State::Pressed) }
      assert_raises(TypeError) { event.with(id:) }
    end
    [-1, 1 << 32].each do |id|
      assert_raises(RangeError) { Event.new(id:, state: State::Pressed) }
      assert_raises(RangeError) { event.with(id:) }
    end
    assert_equal "wrong argument type nil (expected Ferro::GlobalHotkey::HotKeyState)",
      assert_raises(TypeError) { Event.new(id: 7, state: nil) }.message
    assert_equal [0, 4_294_967_295], [0, 4_294_967_295].map { |id| Event.new(id:, state: State::Released).id }
    assert_equal Event.new(id: 8, state: State::Pressed), event.with(id: 8)
    assert_same event, event.with
  end

  # GlobalHotKeyEvent has public fields `id` and `state` and methods
  # `GlobalHotKeyEvent::id(&self)` and `::state(&self)`, each pair taking
  # no argument (src/lib.rs:77-80, :91-100). The fields keep the names on
  # the instance, and the methods are the class methods that take the
  # receiver, as Rust's `GlobalHotKeyEvent::id(&event)` spells them
  # (docs/contributors/design/translation.md, the field-and-method row).
  def test_the_methods_id_and_state_are_class_methods_that_take_the_event
    pressed = Event.new(id: 7, state: State::Pressed)
    released = Event.new(id: 4_294_967_295, state: State::Released)

    assert_equal 7, Event.id(pressed)
    assert_equal 4_294_967_295, Event.id(released)
    assert_same State::Pressed, Event.state(pressed)
    assert_same State::Released, Event.state(released)
  end

  def test_the_class_methods_id_and_state_refuse_what_is_no_event
    [nil, 7, State::Pressed, { id: 7, state: State::Pressed }].each do |value|
      %i[id state].each do |method|
        error = assert_raises(TypeError, "#{method} #{value.inspect}") { Event.public_send(method, value) }
        assert_equal "wrong argument type #{value.class} (expected #{Event})", error.message
      end
    end
    assert_raises(ArgumentError) { Event.id }
    assert_raises(ArgumentError) { Event.state }
  end

  # HotKeyState's integer value is Rust's `as u32`: its declaration order.
  def test_a_states_integer_value_is_its_declaration_order
    assert_equal [0, 1], [State::Pressed.to_i, State::Released.to_i]
  end

  # global-hotkey 0.11.0 src/lib.rs:64: `#[derive(Ord)]`, so core's `Ord::max`
  # and `Ord::min` are bound: the greater or lesser of the two objects, the
  # argument to `max` and the receiver to `min` on a tie.
  def test_states_answer_max_and_min_as_ord_does
    assert_same State::Released, State::Pressed.max(State::Released)
    assert_same State::Released, State::Released.max(State::Pressed)
    assert_same State::Pressed, State::Pressed.min(State::Released)
    assert_same State::Pressed, State::Released.min(State::Pressed)
    assert_same State::Pressed, State::Pressed.max(State::Pressed)
    assert_raises(TypeError) { State::Pressed.max(0) }
    assert_raises(TypeError) { State::Pressed.min(:Released) }
  end

  # An instance of a subclass is still global-hotkey's `HotKeyState`, and
  # `Ord::max` and `Ord::min` take any `HotKeyState`.
  def test_states_answer_max_and_min_for_a_state_of_any_class
    sub_released = Class.new(State).__send__(:new, :Released, State::Released.to_i)
    sub_pressed = Class.new(State).__send__(:new, :Pressed, State::Pressed.to_i)

    assert_same sub_released, sub_released.max(State::Pressed)
    assert_same State::Pressed, sub_released.min(State::Pressed)
    assert_same sub_released, State::Pressed.max(sub_released)
    assert_same sub_released, sub_released.max(sub_pressed)
    assert_same sub_pressed, sub_released.min(sub_pressed)
    assert_raises(TypeError) { sub_released.max(0) }
  end

  # An instance of a subclass is still global-hotkey's `GlobalHotKeyEvent`.
  def test_events_answer_max_and_min_for_an_event_of_any_class
    subclass = Class.new(Event)
    low = Event.new(id: 1, state: State::Released)
    high = subclass.new(id: 2, state: State::Pressed)
    higher = Class.new(Event).new(id: 3, state: State::Pressed)

    assert_same high, high.max(low)
    assert_same low, high.min(low)
    assert_same high, low.max(high)
    assert_same higher, high.max(higher)
    assert_same high, higher.min(high)
    assert_raises(TypeError) { high.max(2) }
  end

  def test_events_answer_max_and_min_as_ord_does
    low = Event.new(id: 1, state: State::Released)
    high = Event.new(id: 2, state: State::Pressed)

    assert_same high, low.max(high)
    assert_same high, high.max(low)
    assert_same low, low.min(high)
    assert_same low, high.min(low)
  end

  def test_equal_events_answer_the_argument_to_max_and_the_receiver_to_min
    first = Event.new(id: 1, state: State::Pressed)
    second = Event.new(id: 1, state: State::Pressed)

    refute_same first, second
    assert_same second, first.max(second)
    assert_same first, first.min(second)
  end

  def test_an_event_refuses_max_and_min_of_what_is_not_an_event
    error = assert_raises(TypeError) { Event.new(id: 1, state: State::Pressed).max(1) }

    assert_equal "wrong argument type Integer (expected Ferro::GlobalHotkey::GlobalHotKeyEvent)", error.message
    assert_raises(TypeError) { Event.new(id: 1, state: State::Pressed).min(State::Pressed) }
  end

  def test_events_order_by_id_then_state
    first = Event.new(id: 1, state: State::Released)
    second = Event.new(id: 2, state: State::Pressed)
    pressed = Event.new(id: 1, state: State::Pressed)

    assert_equal [pressed, first, second], [second, first, pressed].sort
    assert_equal pressed, Event.new(1, State::Pressed)
    assert_nil pressed <=> 1
  end

  # global-hotkey derives PartialEq and Eq for GlobalHotKeyEvent
  # (src/lib.rs:74) and no Hash, so == compares by value and eql? and hash
  # stay Ruby's identity (docs/contributors/design/translation.md).
  def test_an_event_compares_by_value_and_keeps_rubys_eql_and_hash
    event = Event.new(id: 1, state: State::Pressed)
    same = Event.new(id: 1, state: State::Pressed)

    assert_equal event, same
    refute event.eql?(same)
    refute_equal event.hash, same.hash
    assert_nil({ event => 1 }[same])
    assert event.eql?(event)
    assert_equal event.hash, event.hash
  end

  def test_states_and_events_survive_marshal
    event = Event.new(id: 1, state: State::Released)
    copy = Marshal.load(Marshal.dump(event))

    assert_same State::Released, copy.state
    assert_equal event, copy
    assert_raises(ArgumentError) { State._load("Held") }
  end

  def test_an_event_is_a_shareable_value
    event = Event.new(id: 1, state: State::Pressed)

    assert_equal [1, State::Pressed], [event.id, event.state]
    assert Ractor.shareable?(Ractor.make_shareable(event))
  end

  # The handler thread on every platform, with no key press: the native
  # handler_forward hook hands an event to the very handler
  # set_event_handler installs, as global-hotkey would (src/lib.rs:126-132),
  # and the thread reads it through the native wait. The hooks exist only
  # in the repository's build (the test-hooks feature).
  def test_the_handler_thread_gets_each_forwarded_event
    (events, pending), = in_child(<<~RUBY)
      g = Ferro::GlobalHotkey
      native = g.const_get(:Native)
      queue = Thread::Queue.new
      g::GlobalHotKeyEvent.set_event_handler { |event| queue << event }
      native.__send__(:handler_forward, g::GlobalHotKeyEvent.new(9, g::HotKeyState::Pressed))
      native.__send__(:handler_forward, g::GlobalHotKeyEvent.new(9, g::HotKeyState::Released))
      events = Array.new(2) { queue.pop(timeout: 10) }
      [events.compact.map(&:debug), native.__send__(:handler_pending)]
    RUBY

    assert_equal ["GlobalHotKeyEvent { id: 9, state: Pressed }", "GlobalHotKeyEvent { id: 9, state: Released }"], events
    assert_equal 0, pending
  end

  # A handler that raises ends its thread, as a Rust handler's panic ends
  # global-hotkey's X11 thread on Linux; later events are dropped rather
  # than kept where nobody reads them, so none waits in the channel.
  def test_after_a_handler_raises_later_events_are_dropped
    (status, pending), errors = in_child(<<~RUBY)
      g = Ferro::GlobalHotkey
      native = g.const_get(:Native)
      g::GlobalHotKeyEvent.set_event_handler { |_| raise "handler failed" }
      thread = g::GlobalHotKeyEvent.instance_variable_get(:@handler_thread)
      native.__send__(:handler_forward, g::GlobalHotKeyEvent.new(1, g::HotKeyState::Pressed))
      thread.join(10) rescue nil
      3.times { native.__send__(:handler_forward, g::GlobalHotKeyEvent.new(1, g::HotKeyState::Released)) }
      [thread.status.inspect, native.__send__(:handler_pending)]
    RUBY

    assert_equal ["nil", 0], [status, pending]
    assert_includes errors, "handler failed"
  end

  # Kernel#loop rescues StopIteration, which would end the handler's
  # thread as if it had finished. The hook forwards an event, so no key
  # press is needed; the loop, the thread, and Ruby's report are the gem's
  # own.
  def test_a_handler_that_raises_stop_iteration_ends_its_thread_with_a_report
    (status, raised), errors = in_child(<<~RUBY)
      native = Ferro::GlobalHotkey.const_get(:Native)
      Ferro::GlobalHotkey::GlobalHotKeyEvent.set_event_handler { |_| raise StopIteration, "handler stopped" }
      thread = Ferro::GlobalHotkey::GlobalHotKeyEvent.instance_variable_get(:@handler_thread)
      native.__send__(:handler_forward, Ferro::GlobalHotkey::GlobalHotKeyEvent.new(1, Ferro::GlobalHotkey::HotKeyState::Pressed))
      thread.join(10) rescue nil
      raised = begin
        thread.value
        nil
      rescue StopIteration => e
        e.message
      end
      [thread.status.inspect, raised]
    RUBY

    assert_equal ["nil", "handler stopped"], [status, raised]
    assert_includes errors, "handler stopped"
  end

  def test_set_event_handler_takes_a_handler_or_a_block_not_both
    assert_raises(ArgumentError) { Event.set_event_handler(proc {}) { nil } }
    assert_raises(TypeError) { Event.set_event_handler(42) }
  end

  # A Copy value: dup and clone answer the value itself, as for an
  # Integer, so a copy is the same object, shareable and one Hash key,
  # and cannot be unfrozen (translation.md, "a Copy type's value").
  def test_dup_and_clone_answer_the_value_itself
    value = State::Pressed

    assert_same value, value.dup
    assert_same value, value.clone
    assert_same value, value.clone(freeze: true)
    assert_same value, value.clone(freeze: nil)
    error = assert_raises(ArgumentError) { value.clone(freeze: false) }
    assert_equal "can't unfreeze #{value.class}", error.message
    assert_equal 1, { value => 1 }[value.dup]
  end
end
