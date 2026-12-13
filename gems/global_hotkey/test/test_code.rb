# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0 OR MIT
#++

require "test_helper"

# keyboard-types' Code, whose constants code.rb generates from its source.
class TestCode < Minitest::Test
  include HotkeySuite

  Code = Hotkey::Code

  private def codes
    quietly { Code.constants(false).map { |name| Code.const_get(name) }.select { |value| value.is_a?(Code) } }
  end

  # Every constant is a keyboard-types variant, at its discriminant, and
  # there are as many as keyboard-types has.
  def test_the_constants_are_keyboard_types_variants_in_order
    native = GlobalHotkey.const_get(:Native)
    places = codes.sort.map { |code| GlobalHotkey.__send__(:settle, native.code_from_str(code.to_s)) }

    assert_equal native.code_count, codes.size
    assert_equal Array.new(native.code_count) { |place| place }, places
  end

  def test_from_str_takes_the_exact_w3c_name
    assert_same Code::KeyA, Code.from_str("KeyA")
    assert_same Code::F19, Code.from_str("F19")
    error = assert_raises(Hotkey::UnrecognizedCodeError) { Code.from_str("keya") }
    assert_equal "Unrecognized code", error.message
    assert_equal "Unrecognized code", Hotkey::UnrecognizedCodeError.new.message
  end

  # keyboard-types implements Default for Code (src/lib.rs:43-47), which
  # global-hotkey re-exports with the type; the Rust test of the same name
  # in hotkey.rs reads the answer from the crate.
  def test_default_is_unidentified
    assert_same Code::Unidentified, Code.default
    assert_equal "Unidentified", Code.default.debug
  end

  def test_text_debug_and_inspect
    assert_equal "BracketLeft", Code::BracketLeft.to_s
    assert_equal "BracketLeft", Code::BracketLeft.debug
    assert_match(/\A#<Ferro::GlobalHotkey::Hotkey::Code:0x\h+ @name=:BracketLeft, @index=2>\z/, Code::BracketLeft.inspect)
  end

  # Code's integer value is Rust's `as u32`, which global-hotkey puts in
  # the low bits of the id HotKey::new computes (src/hotkey.rs:131), so a
  # hotkey with no modifiers has the code's value as its id.
  def test_to_i_is_the_value_global_hotkey_puts_in_an_id
    codes = Code.constants(false).map { |name| quietly { Code.const_get(name, false) } }.grep(Code)

    assert_equal 216, codes.size
    codes.each { |code| assert_equal Hotkey::HotKey.new(nil, code).id, code.to_i, code.to_s }
    assert_equal 215, Code::ZoomToggle.to_i
    assert_equal 0, Code::Backquote.to_i
  end

  # keyboard-types 0.8.3 src/code.rs:22 derives `Ord`: `max` and `min` answer
  # one of the two objects.
  def test_codes_answer_max_and_min_as_ord_does
    assert_same Code::KeyB, Code::KeyA.max(Code::KeyB)
    assert_same Code::KeyB, Code::KeyB.max(Code::KeyA)
    assert_same Code::KeyA, Code::KeyA.min(Code::KeyB)
    assert_same Code::KeyA, Code::KeyB.min(Code::KeyA)
    assert_raises(TypeError) { Code::KeyA.max("KeyB") }
    assert_raises(TypeError) { Code::KeyA.min(1) }
  end

  # An instance of a subclass is still keyboard-types' `Code`, and `Ord::max`
  # and `Ord::min` take any `Code`. A subclass makes one only through its
  # private `new`, since every lookup answers a predefined value.
  def test_codes_answer_max_and_min_for_a_code_of_any_class
    subclass = Class.new(Code)
    sub_b = subclass.__send__(:new, :KeyB, Code::KeyB.to_i)
    sub_c = Class.new(Code).__send__(:new, :KeyC, Code::KeyC.to_i)

    assert_same sub_b, sub_b.max(Code::KeyA)
    assert_same Code::KeyA, sub_b.min(Code::KeyA)
    assert_same sub_b, Code::KeyA.max(sub_b)
    assert_same sub_c, sub_b.max(sub_c)
    assert_same sub_b, sub_c.min(sub_b)
    assert_raises(TypeError) { sub_b.max("KeyA") }
  end

  def test_codes_order_as_keyboard_types_declares_them
    assert_operator Code::Backquote, :<, Code::Backslash
    assert_operator Code::KeyA, :<, Code::KeyB
    assert_operator Code::F12, :<, Code::F13
    assert_nil Code::KeyA <=> "KeyA"
  end

  def test_hyper_super_and_turbo_are_deprecated
    deprecated = Warning[:deprecated]
    Warning[:deprecated] = true
    %i[Hyper Super Turbo].each do |name|
      assert_output(nil, /#{name} is deprecated/) { Code.const_get(name) }
    end
  ensure
    Warning[:deprecated] = deprecated
  end

  def test_parsing_a_deprecated_code_does_not_warn
    deprecated = Warning[:deprecated]
    Warning[:deprecated] = true
    assert_output(nil, "") { Code.from_str("Super") }
  ensure
    Warning[:deprecated] = deprecated
  end

  def test_a_code_survives_marshal_as_its_constant
    assert_same Code::KeyA, Marshal.load(Marshal.dump(Code::KeyA))
    assert_equal({ Code::KeyA => 1 }, { Marshal.load(Marshal.dump(Code::KeyA)) => 1 })
  end

  def test_codes_are_frozen_singletons
    assert_predicate Code::KeyA, :frozen?
    assert Ractor.shareable?(Code::KeyA)
    assert_raises(NoMethodError) { Code.new(:KeyA, 19) }
  end

  # A Copy value: dup and clone answer the value itself, as for an
  # Integer, so a copy is the same object, shareable and one Hash key,
  # and cannot be unfrozen (translation.md, "a Copy type's value").
  def test_dup_and_clone_answer_the_value_itself
    value = Code::KeyA

    assert_same value, value.dup
    assert_same value, value.clone
    assert_same value, value.clone(freeze: true)
    assert_same value, value.clone(freeze: nil)
    error = assert_raises(ArgumentError) { value.clone(freeze: false) }
    assert_equal "can't unfreeze #{value.class}", error.message
    assert_equal 1, { value => 1 }[value.dup]
  end
end
