# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# A class method that makes a new value answers an instance of its receiver,
# as Class#new does, and one that looks up a predefined value answers that
# value (docs/contributors/design/translation.md, "A class method that makes
# a value").
class TestSubclass < Minitest::Test
  include HotkeySuite

  Mods = Hotkey::Modifiers
  HotKey = Hotkey::HotKey
  Event = GlobalHotkey::GlobalHotKeyEvent
  State = GlobalHotkey::HotKeyState

  class NamedModifiers < Mods
  end

  class NamedHotKey < HotKey
  end

  class NamedEvent < Event
  end

  # Tests that each class method of +parent+ that makes a value answers an
  # instance of the class it is called on: +constructors+ maps each one's
  # name to the lambda that calls it on the class it is given.
  def self.constructors_of(parent, named, constructors)
    label = parent.name.split("::").last.downcase

    constructors.each do |name, make|
      define_method(:"test_#{label}_#{name}_on_a_named_subclass_answers_an_instance_of_it") do
        assert_instance_of named, make.call(named)
      end

      define_method(:"test_#{label}_#{name}_on_an_anonymous_subclass_answers_an_instance_of_it") do
        subclass = Class.new(parent)

        assert_instance_of subclass, make.call(subclass)
      end

      define_method(:"test_#{label}_#{name}_on_the_class_itself_answers_an_instance_of_it") do
        assert_instance_of parent, make.call(parent)
      end
    end
  end

  constructors_of Mods, NamedModifiers, {
    empty: lambda(&:empty),
    all: lambda(&:all),
    all_named: lambda(&:all_named),
    default: lambda(&:default),
    from_bits: -> (k) { k.from_bits(1) },
    from_bits_truncate: -> (k) { k.from_bits_truncate(1) },
    from_bits_retain: -> (k) { k.from_bits_retain(1) },
    from_name: -> (k) { k.from_name("SHIFT") },
    from_iter: -> (k) { k.from_iter([Mods::SHIFT, Mods::ALT]) },
  }

  constructors_of HotKey, NamedHotKey, {
    new: -> (k) { k.new(Mods::SHIFT, Hotkey::Code::KeyD) },
    new_with_repeat: -> (k) { k.new_with_repeat(Mods::SHIFT, Hotkey::Code::KeyD, true) },
    from_str: -> (k) { k.from_str("shift+KeyD") },
    try_from: -> (k) { k.try_from("shift+KeyD") },
  }

  constructors_of Event, NamedEvent, {
    new: -> (k) { k.new(id: 7, state: State::Pressed) },
  }

  def test_all_on_a_subclass_holds_every_flag
    assert_equal Mods.all.bits, Class.new(Mods).all.bits
  end

  # global-hotkey sets its handler once for the process (src/lib.rs:118-124),
  # so a call through a subclass of GlobalHotKeyEvent after the first sets
  # nothing, as a later call on the class itself sets nothing: it starts no
  # second handler thread, which would take some of the first handler's
  # events. The hooks forward the events, so no key press is needed.
  def test_set_event_handler_on_a_subclass_after_the_first_call_sets_nothing
    (firsts, seconds, threads), = in_child(<<~RUBY)
      g = Ferro::GlobalHotkey
      native = g.const_get(:Native)
      first = Thread::Queue.new
      second = Thread::Queue.new
      g::GlobalHotKeyEvent.set_event_handler { |event| first << event.id }
      Class.new(g::GlobalHotKeyEvent).set_event_handler { |event| second << event.id }
      ids = (1..20).to_a
      ids.each { |id| native.__send__(:handler_forward, g::GlobalHotKeyEvent.new(id, g::HotKeyState::Pressed)) }
      deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 5
      got = []
      while got.size + second.size < ids.size && Process.clock_gettime(Process::CLOCK_MONOTONIC) < deadline
        id = first.pop(timeout: 0.1)
        got << id if id
      end
      [got, second.size, Thread.list.count { |thread| thread.name == "ferro-global_hotkey handler" }]
    RUBY

    assert_equal (1..20).to_a, firsts
    assert_equal [0, 1], [seconds, threads]
  end

  def test_a_code_lookup_answers_the_predefined_value_whatever_the_receiver
    code = Class.new(Hotkey::Code)

    assert_same Hotkey::Code::KeyD, code.from_str("KeyD")
    assert_same Hotkey::Code.default, code.default
  end
end
