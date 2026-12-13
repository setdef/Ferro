# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0
#++

require "test_helper"

# tao's ModifiersState (tao 0.38.0 src/keyboard.rs:85-130), with the
# methods bitflags 2.13.2 gives it.
class TestModifiersState < Minitest::Test
  include TaoSuite

  Mods = Ferro::Tao::ModifiersState

  # The table the Rust test the_ruby_side_s_flags_are_taos reads from
  # bitflags itself.
  TABLE = [["SHIFT", 0x4], ["CONTROL", 0x20], ["ALT", 0x100], ["SUPER", 0x800]].freeze

  def test_the_constants_are_taos_flags_in_its_order
    assert_equal TABLE, TABLE.map { |name, _| [name, Mods.const_get(name).bits] }
    assert_equal TABLE, Mods::FLAGS.map { |flag| [flag.name, flag.value.bits] }
    assert_equal 0x924, Mods.all.bits
    assert_instance_of Mods::Flag, Mods::FLAGS.first
    assert(Mods::FLAGS.all? { |flag| flag.value.is_a?(Mods) && flag.is_named })
    assert(Ractor.shareable?(Mods::FLAGS))
    refute_includes Mods.constants, :ALL
  end

  # bitflags derives only Debug for Flag (src/traits.rs:13), so ==, eql?,
  # and hash are Ruby's identity, where Data's would compare the fields.
  def test_a_flag_compares_by_identity
    flag = Mods::Flag.new("SHIFT", Mods::SHIFT)
    same = Mods::Flag.new("SHIFT", Mods::SHIFT)

    refute_equal flag, same
    refute flag.eql?(same)
    refute_equal flag.hash, same.hash
    assert_equal flag, flag
    assert_equal flag.to_h, same.to_h
    assert_predicate Mods::Flag.new("", Mods::SHIFT), :is_unnamed
  end

  # Flag::new takes a `&'static str` and a `B` (src/traits.rs:21-28), so
  # new and with raise where the wrong field is given.
  def test_a_flag_checks_its_fields_and_freezes_its_name
    error = assert_raises(TypeError) { Mods::Flag.new(:SHIFT, Mods::SHIFT) }
    assert_equal "wrong argument type Symbol (expected String)", error.message
    error = assert_raises(TypeError) { Mods::Flag.new("SHIFT", 0x4) }
    assert_equal "wrong argument type Integer (expected #{Mods})", error.message
    assert_raises(TypeError) { Mods::FLAGS.first.with(value: nil) }
    given = +"SHIFT"
    flag = Mods::Flag.new(given, Mods::SHIFT)

    assert_predicate flag.name, :frozen?
    refute_predicate given, :frozen?
    assert_equal({ name: "SHIFT", value: Mods::ALT }, flag.with(value: Mods::ALT).to_h)
    assert_same flag, flag.with
  end

  def test_operators_follow_bitflags
    both = Mods::SHIFT | Mods::ALT

    assert_equal 0x104, both.bits
    assert_equal Mods::ALT, both & Mods::ALT
    assert_equal Mods::SHIFT, both - Mods::ALT
    assert_equal Mods::SHIFT, both ^ Mods::ALT
    assert_equal both | Mods::SUPER, both ^ Mods::SUPER
    assert_equal both, Mods::SHIFT.union(Mods::ALT)
    assert_equal Mods.all - Mods::SHIFT, ~Mods::SHIFT
    assert_equal Mods.all, Mods.from_bits_retain(0x1_0000).complement
    assert_raises(TypeError) { both | 4 }
  end

  def test_bits_convert_as_a_u32
    assert_equal Mods::CONTROL, Mods.from_bits(0x20)
    assert_nil Mods.from_bits(0x1_0020)
    assert_equal Mods::CONTROL, Mods.from_bits_truncate(0x1_0020)
    assert_equal 0x1_0020, Mods.from_bits_retain(0x1_0020).bits
    assert_raises(RangeError) { Mods.from_bits_retain(1 << 32) }
    assert_raises(RangeError) { Mods.from_bits_retain(-1) }
    assert_raises(TypeError) { Mods.from_bits(4.0) }
    error = assert_raises(TypeError) { Mods.from_bits(nil) }
    assert_equal "no implicit conversion of nil into Integer", error.message
  end

  def test_known_and_unknown_bits
    mixed = Mods.from_bits_retain(0x1_0004)

    assert_equal 0x4, mixed.known_bits
    assert_equal 0x1_0000, mixed.unknown_bits
    assert_predicate mixed, :contains_unknown_bits
    refute_predicate Mods::SHIFT, :contains_unknown_bits
    assert_equal Mods.all, Mods.all_named
  end

  def test_from_name_takes_exact_names
    assert_equal Mods::SUPER, Mods.from_name("SUPER")
    assert_nil Mods.from_name("super")
    assert_nil Mods.from_name("")
    assert_raises(TypeError) { Mods.from_name(:SUPER) }
  end

  def test_predicates_and_taos_questions
    assert_predicate Mods.empty, :is_empty
    assert_predicate Mods.default, :is_empty
    assert_predicate Mods.all, :is_all
    assert((Mods::SHIFT | Mods::ALT).contains(Mods::SHIFT))
    refute Mods::SHIFT.contains(Mods::SHIFT | Mods::ALT)
    assert Mods::SHIFT.intersects(Mods::SHIFT | Mods::ALT)
    assert [Mods.all.shift_key, Mods.all.control_key, Mods.all.alt_key, Mods.all.super_key].all?
    refute [Mods.empty.shift_key, Mods.empty.control_key, Mods.empty.alt_key, Mods.empty.super_key].any?
    assert [Mods::SHIFT.shift_key, Mods::CONTROL.control_key, Mods::ALT.alt_key, Mods::SUPER.super_key].all?
    refute Mods::SHIFT.super_key
  end

  def test_iteration_yields_flags_in_order_then_unknown_bits
    mods = Mods::SHIFT | Mods::ALT | Mods.from_bits_retain(0x1_0000)

    assert_equal [["SHIFT", Mods::SHIFT], ["ALT", Mods::ALT]], mods.iter_names.to_a
    assert_equal [Mods::SHIFT, Mods::ALT, Mods.from_bits_retain(0x1_0000)], mods.iter.to_a
    assert_equal TABLE, Mods.iter_defined_names.map { |name, flag| [name, flag.bits] }
    assert_equal ["SHIFT"], Mods::SHIFT.iter_equal_names.to_a
    assert_equal [], (Mods::SHIFT | Mods::ALT).iter_equal_names.to_a
    seen = []
    mods.each { |flag| seen << flag }
    assert_equal mods.iter.to_a, seen
    assert_instance_of Mods::Iter, mods.each
  end

  # bitflags' iterators derive neither Copy nor Clone (src/iter.rs).
  def test_an_iterator_refuses_dup_and_clone_and_has_no_public_constructor
    mods = Mods::SHIFT | Mods::ALT
    {
"Iter" => mods.iter,
"IterNames" => mods.iter_names,
"IterDefinedNames" => Mods.iter_defined_names,
"IterEqualNames" => mods.iter_equal_names,
}.each do |name, iterator|
      assert_kind_of Enumerator, iterator
      error = assert_raises(TypeError) { iterator.dup }
      assert_equal "can't copy #{iterator.class}: bitflags' #{name} is not Clone", error.message
      assert_raises(TypeError) { iterator.clone }
    end
    assert_raises(NoMethodError) { Mods::Iter.new(Mods::SHIFT) }
    assert_raises(NoMethodError) { Mods::IterDefinedNames.new }
  end

  def test_iter_names_remaining_is_what_it_has_not_yielded
    unknown = Mods.from_bits_retain(0x1_0000)
    names = (Mods::SHIFT | Mods::ALT | unknown).iter_names

    assert_equal ["SHIFT", Mods::SHIFT], names.next
    assert_equal Mods::ALT | unknown, names.remaining
    assert_equal ["ALT", Mods::ALT], names.next
    assert_equal unknown, names.remaining
    assert_raises(StopIteration) { names.next }
  end

  def test_from_iter_is_the_union_of_what_it_is_given
    unknown = Mods.from_bits_retain(0x1_0004)

    assert_equal Mods::ALT | Mods::SHIFT, Mods.from_iter([Mods::SHIFT, Mods::ALT])
    assert_equal Mods.empty, Mods.from_iter([])
    assert_equal unknown, Mods.from_iter(unknown)
    assert_equal Mods::CONTROL, Mods.from_iter(Set[Mods::CONTROL])
    error = assert_raises(TypeError) { Mods.from_iter(4) }
    assert_equal "wrong argument type Integer (must respond to :each)", error.message
    assert_raises(TypeError) { Mods.from_iter([Mods::SHIFT, 0x20]) }
  end

  def test_debug_is_bitflags_debug_text
    assert_equal "ModifiersState(SHIFT | CONTROL)", (Mods::CONTROL | Mods::SHIFT).debug
    assert_equal "ModifiersState(0x0)", Mods.empty.debug
    assert_equal "ModifiersState(ALT | 0x10000)", Mods.from_bits_retain(0x1_0100).debug
    assert_equal 'Flag { name: "SHIFT", value: ModifiersState(SHIFT) }', Mods::FLAGS.first.debug
    assert_equal 'Flag { name: "", value: ModifiersState(0x10000) }', Mods::Flag.new("", Mods.from_bits_retain(0x1_0000)).debug
  end

  # tao derives Clone, Copy, Default, Debug, and PartialEq
  # (src/keyboard.rs:109), and no Eq, Hash, or order: == compares bits,
  # eql? and hash stay Ruby's identity, and there is no <=>.
  def test_equality_follows_partial_eq_alone
    second = Mods.from_bits(0x4)

    refute_same Mods::SHIFT, second
    assert_equal Mods::SHIFT, second
    refute Mods::SHIFT == 4
    refute Mods::SHIFT.eql?(second)
    refute_equal Mods::SHIFT.hash, second.hash
    refute_respond_to Mods::SHIFT, :max
    refute_kind_of Comparable, Mods::SHIFT
    assert_nil Mods::SHIFT <=> Mods::ALT
    assert_raises(NoMethodError) { Mods.new(1) }
  end

  # A Copy value: dup and clone answer the value itself, as for an Integer
  # (translation.md, "a Copy type's value").
  def test_dup_and_clone_answer_the_value_itself
    value = Mods::SHIFT | Mods::ALT

    assert_same value, value.dup
    assert_same value, value.clone
    assert_same value, value.clone(freeze: nil)
    error = assert_raises(ArgumentError) { value.clone(freeze: false) }
    assert_equal "can't unfreeze #{value.class}", error.message
    assert Ractor.shareable?(value)
  end
end
