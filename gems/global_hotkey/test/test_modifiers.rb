# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0 OR MIT
#++

require "test_helper"

# keyboard-types' Modifiers, with the methods bitflags gives it.
class TestModifiers < Minitest::Test
  include HotkeySuite

  Mods = Hotkey::Modifiers

  # The Ruby constants are bitflags' own flag table, in its order.
  def test_the_constants_are_bitflags_flags
    native = GlobalHotkey.const_get(:Native).modifier_flags
    ruby = quietly { native.map { |name, _| [name, Mods.const_get(name).bits] } }

    assert_equal native, ruby
    assert_equal 14, native.size
    assert_equal native.sum { |_, bits| bits }, Mods.all.bits
  end

  # Modifiers::FLAGS is bitflags' Flags::FLAGS: the flag table itself.
  def test_flags_is_bitflags_flag_table
    native = GlobalHotkey.const_get(:Native).modifier_flags

    assert_equal native, Mods::FLAGS.map { |flag| [flag.name, flag.value.bits] }
    assert_instance_of Mods::Flag, Mods::FLAGS.first
    assert(Mods::FLAGS.all? { |flag| flag.is_a?(Mods::Flag) && flag.value.is_a?(Mods) })
    assert(Mods::FLAGS.all?(&:is_named))
    assert(Mods::FLAGS.none?(&:is_unnamed))
    assert(Ractor.shareable?(Mods::FLAGS))
    assert_predicate Mods::FLAGS, :frozen?
  end

  # bitflags derives only Debug for Flag (src/traits.rs:13), so Rust code
  # cannot compare two, and neither can Ruby code: ==, eql?, and hash are
  # Ruby's identity, where Data's would compare the fields.
  def test_a_flag_compares_by_identity
    flag = Mods::Flag.new("SHIFT", Mods::SHIFT)
    same = Mods::Flag.new("SHIFT", Mods::SHIFT)

    refute_equal flag, same
    refute flag.eql?(same)
    refute_equal flag.hash, same.hash
    assert_equal flag, flag
    assert flag.eql?(flag)
    assert_equal flag.to_h, same.to_h
  end

  def test_an_unnamed_flag_has_an_empty_name
    flag = Mods::Flag.new("", Mods::SHIFT)

    assert_predicate flag, :is_unnamed
    refute_predicate flag, :is_named
  end

  # Flag::new takes a `&'static str` and a `B` (bitflags src/traits.rs:21-28),
  # so a Rust call of other types does not compile: new and with raise where
  # the wrong field is given, not at the next call that reads it.
  def test_a_flag_checks_its_fields
    [1, nil, :SHIFT, ["SHIFT"]].each do |name|
      error = assert_raises(TypeError, "name #{name.inspect}") { Mods::Flag.new(name, Mods::SHIFT) }
      assert_match(/\Awrong argument type .+ \(expected String\)\z/, error.message)
      assert_raises(TypeError) { Mods::Flag.new(name:, value: Mods::SHIFT) }
      assert_raises(TypeError) { Mods::FLAGS.first.with(name:) }
    end
    [1, nil, 0x200, "SHIFT"].each do |value|
      error = assert_raises(TypeError, "value #{value.inspect}") { Mods::Flag.new("SHIFT", value) }
      named = value.nil? ? "nil" : value.class
      assert_equal "wrong argument type #{named} (expected #{Mods})", error.message
      assert_raises(TypeError) { Mods::Flag.new(name: "SHIFT", value:) }
      assert_raises(TypeError) { Mods::FLAGS.first.with(value:) }
    end
  end

  def test_a_flags_with_answers_a_checked_copy_that_keeps_the_other_field
    flag = Mods::Flag.new("SHIFT", Mods::SHIFT)
    changed = flag.with(value: Mods::ALT)

    assert_equal({ name: "SHIFT", value: Mods::ALT }, changed.to_h)
    assert_instance_of Mods::Flag, changed
    assert_predicate changed, :frozen?
    assert_same flag, flag.with
    assert_equal "ALT", flag.with(name: "ALT").name
    assert_raises(ArgumentError) { flag.with(bits: 1) }
    assert_raises(ArgumentError) { flag.with(Mods::SHIFT) }
  end

  # A Rust flag's name is a `&'static str`, which nothing changes, so the
  # name is frozen, and the caller's own String stays as it was.
  def test_a_flags_name_is_frozen
    given = +"SHIFT"
    flag = Mods::Flag.new(given, Mods::SHIFT)

    assert_predicate flag.name, :frozen?
    refute_predicate given, :frozen?
    assert_equal "SHIFT", flag.name
    assert_predicate Mods::Flag.new(name: +"ALT", value: Mods::ALT).name, :frozen?
    assert_predicate flag.with(name: +"ALT").name, :frozen?
  end

  def test_known_and_unknown_bits
    mixed = Mods.from_bits_retain(0x1_0000 | 0x200)

    assert_equal 0x200, mixed.known_bits
    assert_equal 0x1_0000, mixed.unknown_bits
    assert_predicate mixed, :contains_unknown_bits
    refute_predicate Mods::SHIFT, :contains_unknown_bits
    assert_equal 0, Mods::SHIFT.unknown_bits
    assert_equal 0x8000_0000, Mods.from_bits_retain(0x8000_0000).unknown_bits
    assert_equal Mods.all, Mods.all_named
  end

  def test_hyper_and_super_are_deprecated
    assert_output(nil, /SUPER is deprecated/) do
      deprecated = Warning[:deprecated]
      Warning[:deprecated] = true
      Mods::SUPER
    ensure
      Warning[:deprecated] = deprecated
    end
  end

  def test_operators_follow_bitflags
    both = Mods::SHIFT | Mods::ALT

    assert_equal 0x201, both.bits
    assert_equal Mods::ALT, both & Mods::ALT
    assert_equal Mods::SHIFT, both - Mods::ALT
    assert_equal Mods::SHIFT, both ^ Mods::ALT
    assert_equal Mods::SHIFT | Mods::ALT | Mods::META, both ^ Mods::META
    assert_equal both, Mods::SHIFT.union(Mods::ALT)
    assert_equal Mods::ALT, both.intersection(Mods::ALT)
    assert_equal Mods::SHIFT, both.difference(Mods::ALT)
    assert_equal Mods::SHIFT, both.symmetric_difference(Mods::ALT)
    assert_raises(TypeError) { both | 1 }
  end

  def test_complement_drops_unknown_bits
    assert_predicate(~Mods.all, :is_empty)
    assert_equal Mods.all - Mods::SHIFT, ~Mods::SHIFT
    assert_equal Mods.all, Mods.from_bits_retain(0x1_0000).complement
  end

  def test_bits_that_are_not_an_integer_raise_a_type_error
    [8.0, 1.5, Rational(8), "8", nil, true].each do |bits|
      assert_raises(TypeError, "bits #{bits.inspect}") { Mods.from_bits(bits) }
      assert_raises(TypeError) { Mods.from_bits_truncate(bits) }
      assert_raises(TypeError) { Mods.from_bits_retain(bits) }
    end
    assert_equal "no implicit conversion of nil into Integer", assert_raises(TypeError) { Mods.from_bits(nil) }.message
  end

  def test_from_bits_and_its_variants
    assert_equal Mods::CONTROL, Mods.from_bits(0x8)
    assert_nil Mods.from_bits(0x1_0008)
    assert_equal Mods::CONTROL, Mods.from_bits_truncate(0x1_0008)
    assert_equal 0x1_0008, Mods.from_bits_retain(0x1_0008).bits
    assert_raises(RangeError) { Mods.from_bits_retain(1 << 32) }
    assert_raises(RangeError) { Mods.from_bits_retain(-1) }
  end

  def test_from_name_takes_exact_names
    assert_equal Mods::SHIFT, Mods.from_name("SHIFT")
    assert_nil Mods.from_name("shift")
    assert_equal 0x2000, Mods.from_name("SUPER").bits
  end

  def test_predicates
    assert_predicate Mods.empty, :is_empty
    assert_predicate Mods.default, :is_empty
    assert_predicate Mods.all, :is_all
    refute_predicate Mods::SHIFT, :is_all
    assert((Mods::SHIFT | Mods::ALT).contains(Mods::SHIFT))
    refute Mods::SHIFT.contains(Mods::SHIFT | Mods::ALT)
    assert Mods::SHIFT.intersects(Mods::SHIFT | Mods::ALT)
    refute Mods::SHIFT.intersects(Mods::ALT)
  end

  def test_keyboard_types_helpers
    all = Mods::SHIFT | Mods::CONTROL | Mods::ALT | Mods::META

    assert [all.shift, all.ctrl, all.alt, all.meta].all?
    refute [Mods.empty.shift, Mods.empty.ctrl, Mods.empty.alt, Mods.empty.meta].any?
  end

  def test_iteration_yields_flags_in_order_then_unknown_bits
    mods = Mods::SHIFT | Mods::ALT | Mods.from_bits_retain(0x1_0000)

    assert_equal [["ALT", Mods::ALT], ["SHIFT", Mods::SHIFT]], mods.iter_names.to_a
    assert_equal [Mods::ALT, Mods::SHIFT, Mods.from_bits_retain(0x1_0000)], mods.iter.to_a
    assert_equal [], Mods.empty.iter.to_a
  end

  # bitflags' iter_defined_names yields each named flag of FLAGS, and
  # iter_equal_names the names of those whose bits equal the value's
  # (src/iter.rs:153-214), so a single flag has its own name and a
  # combination none. Rust's table comes from bitflags itself.
  def test_defined_and_equal_names_follow_bitflags
    native = GlobalHotkey.const_get(:Native).modifier_flags

    assert_equal native, Mods.iter_defined_names.map { |name, flag| [name, flag.bits] }
    assert_instance_of Mods::IterDefinedNames, Mods.iter_defined_names
    assert_equal ["SHIFT"], Mods::SHIFT.iter_equal_names.to_a
    assert_equal ["SUPER"], quietly { Mods::SUPER }.iter_equal_names.to_a
    assert_equal [], (Mods::SHIFT | Mods::ALT).iter_equal_names.to_a
    assert_equal [], Mods.empty.iter_equal_names.to_a
    assert_instance_of Mods::IterEqualNames, Mods::SHIFT.iter_equal_names
  end

  # bitflags' iter and iter_names return iterators (src/iter.rs), so the
  # Ruby methods return Enumerators, never Arrays
  # (docs/contributors/design/translation.md: iterators); IntoIterator is
  # each.
  def test_iterators_are_enumerators_and_into_iterator_is_each
    mods = Mods::SHIFT | Mods::ALT

    assert_instance_of Mods::Iter, mods.iter
    assert_instance_of Mods::IterNames, mods.iter_names
    [mods.iter, mods.iter_names, mods.iter_equal_names, Mods.iter_defined_names].each do |iterator|
      assert_kind_of Enumerator, iterator
    end
    assert_equal Mods::ALT, mods.iter.next
    assert_instance_of Mods::Iter, mods.each
    seen = []
    mods.each { |flag| seen << flag }
    assert_equal [Mods::ALT, Mods::SHIFT], seen
  end

  # bitflags' Iter, IterNames, IterDefinedNames, and IterEqualNames derive
  # neither Copy nor Clone (src/iter.rs:13-16, :67-72, :153-156, :187-190),
  # so no Rust caller can copy one. Enumerator's dup would make a second
  # iterator, so dup and clone of each raise TypeError, as the translation
  # table's row for a type with neither has it.
  def test_an_iterator_refuses_dup_and_clone
    mods = Mods::SHIFT | Mods::ALT
    iterators = {
      "Iter" => mods.iter,
      "IterNames" => mods.iter_names,
      "IterDefinedNames" => Mods.iter_defined_names,
      "IterEqualNames" => mods.iter_equal_names,
    }
    iterators.each do |name, iterator|
      [:dup, :clone].each do |copy|
        assert_copy_refused(iterator, "bitflags' #{name}") { iterator.public_send(copy) }
      end
      [true, false].each do |freeze|
        assert_copy_refused(iterator, "bitflags' #{name}") { iterator.clone(freeze:) }
      end
    end
  end

  private def assert_copy_refused(iterator, crate_type)
    error = assert_raises(TypeError, crate_type) { yield }
    assert_equal "can't copy #{iterator.class}: #{crate_type} is not Clone", error.message
  end

  def test_the_iterator_classes_have_no_public_constructor
    [Mods::Iter, Mods::IterDefinedNames, Mods::IterEqualNames].each do |iterator|
      assert_raises(NoMethodError) { iterator.new }
    end
  end

  # bitflags' IterNames removes each flag's bits from what remains before
  # it yields the flag, so remaining is what is left to yield, and once
  # the names run out, the bits no named flag covers (src/iter.rs:97-138).
  def test_iter_names_remaining_is_what_it_has_not_yielded
    unknown = Mods.from_bits_retain(0x1_0000)
    names = (Mods::SHIFT | Mods::ALT | unknown).iter_names

    assert_equal Mods::SHIFT | Mods::ALT | unknown, names.remaining
    assert_equal ["ALT", Mods::ALT], names.next
    assert_equal Mods::SHIFT | unknown, names.remaining
    assert_equal ["SHIFT", Mods::SHIFT], names.next
    assert_equal unknown, names.remaining
    assert_raises(StopIteration) { names.next }
    assert_equal unknown, names.remaining

    all = Mods.all.iter_names
    assert_equal 14, all.to_a.size
    assert_equal Mods.empty, all.remaining
    assert_equal Mods.empty, Mods.empty.iter_names.remaining
    assert_raises(NoMethodError) { Mods::IterNames.new(Mods::SHIFT) }
  end

  # bitflags' FromIterator starts from empty and inserts each value
  # (src/public.rs:489-513), so it takes any iterable of flags values,
  # unknown bits included, and round-trips with iter, as bitflags' Iter
  # notes (src/iter.rs:47-49).
  def test_from_iter_is_the_union_of_what_it_is_given
    unknown = Mods.from_bits_retain(0x1_0200)

    assert_equal Mods::ALT | Mods::SHIFT, Mods.from_iter([Mods::SHIFT, Mods::ALT])
    assert_equal Mods.empty, Mods.from_iter([])
    assert_equal unknown, Mods.from_iter(unknown.iter)
    assert_equal unknown, Mods.from_iter(unknown)
    assert_equal Mods::CONTROL, Mods.from_iter(Set[Mods::CONTROL])
  end

  def test_from_iter_raises_a_type_error_for_anything_but_flags_values
    error = assert_raises(TypeError) { Mods.from_iter(Mods::SHIFT.bits) }
    assert_equal "wrong argument type Integer (must respond to :each)", error.message
    error = assert_raises(TypeError) { Mods.from_iter([Mods::SHIFT, 0x8]) }
    assert_equal "wrong argument type Integer (expected #{Mods})", error.message
  end

  def test_debug_is_bitflags_debug_text
    assert_equal "Modifiers(CONTROL | SHIFT)", (Mods::SHIFT | Mods::CONTROL).debug
    assert_equal "Modifiers(0x0)", Mods.empty.debug
    assert_equal "Modifiers(ALT | 0x10000)", Mods.from_bits_retain(0x1_0001).debug
    assert_match(/\A#<Ferro::GlobalHotkey::Hotkey::Modifiers:0x\h+ @bits=512>\z/, Mods::SHIFT.inspect)
  end

  # bitflags derives Debug for Flag (src/traits.rs:13); the Rust test
  # checks the text against every real flag.
  def test_a_flags_debug_is_bitflags_derived_debug
    assert_equal 'Flag { name: "SHIFT", value: Modifiers(SHIFT) }', Mods::FLAGS.find { |flag| flag.name == "SHIFT" }.debug
    assert_equal 'Flag { name: "", value: Modifiers(0x10000) }', Mods::Flag.new("", Mods.from_bits_retain(0x1_0000)).debug
  end

  # The known bits were a private constant the signatures declared
  # public, which RBS cannot mark private; Modifiers.all holds them now.
  def test_no_private_constant_backs_the_known_bits
    refute Mods.const_defined?(:ALL_BITS, false)
    assert_equal 0x3FFF, Mods.all.bits
    assert_equal 0x3FFF, Mods.from_bits_truncate(0xFFFF_FFFF).bits
  end

  # keyboard-types 0.8.3 src/modifiers.rs:13 derives `Ord`: `max` and `min`
  # answer one of the two objects, and on a tie `max` the argument.
  def test_values_answer_max_and_min_as_ord_does
    assert_same Mods::SHIFT, Mods::ALT.max(Mods::SHIFT)
    assert_same Mods::SHIFT, Mods::SHIFT.max(Mods::ALT)
    assert_same Mods::ALT, Mods::ALT.min(Mods::SHIFT)
    assert_same Mods::ALT, Mods::SHIFT.min(Mods::ALT)
    assert_raises(TypeError) { Mods::ALT.max(1) }
    assert_raises(TypeError) { Mods::ALT.min(nil) }
  end

  # An instance of a subclass is still keyboard-types' `Modifiers`, and
  # `Ord::max` and `Ord::min` take any `Modifiers`.
  def test_values_answer_max_and_min_for_a_value_of_any_class
    sub_shift = Class.new(Mods).from_bits_retain(Mods::SHIFT.bits)
    sub_control = Class.new(Mods).from_bits_retain(Mods::CONTROL.bits)

    assert_same sub_shift, sub_shift.max(Mods::ALT)
    assert_same Mods::ALT, sub_shift.min(Mods::ALT)
    assert_same sub_shift, Mods::ALT.max(sub_shift)
    assert_same sub_shift, sub_shift.max(sub_control)
    assert_same sub_control, sub_shift.min(sub_control)
    assert_raises(TypeError) { sub_shift.max(1) }
  end

  def test_equal_values_answer_the_argument_to_max_and_the_receiver_to_min
    second = Mods.from_bits_retain(Mods::SHIFT.bits)

    refute_same Mods::SHIFT, second
    assert_same second, Mods::SHIFT.max(second)
    assert_same Mods::SHIFT, Mods::SHIFT.min(second)
  end

  def test_values_order_and_hash_by_bits
    assert_operator Mods::ALT, :<, Mods::SHIFT
    assert_nil Mods::ALT <=> 1
    assert Mods::SHIFT.eql?(Mods.from_bits(0x200))
    assert_equal({ Mods::SHIFT => 1 }, { Mods.from_name("SHIFT") => 1 })
    assert_predicate Mods::SHIFT, :frozen?
    assert Ractor.shareable?(Mods::SHIFT)
    assert_raises(NoMethodError) { Mods.new(1) }
  end

  # A Copy value: dup and clone answer the value itself, as for an
  # Integer, so a copy is the same object, shareable and one Hash key,
  # and cannot be unfrozen (translation.md, "a Copy type's value").
  def test_dup_and_clone_answer_the_value_itself
    value = Mods::SHIFT | Mods::ALT

    assert_same value, value.dup
    assert_same value, value.clone
    assert_same value, value.clone(freeze: true)
    assert_same value, value.clone(freeze: nil)
    error = assert_raises(ArgumentError) { value.clone(freeze: false) }
    assert_equal "can't unfreeze #{value.class}", error.message
    assert_equal 1, { value => 1 }[value.dup]
  end
end
