# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"

# The crate's `parser` module (urlpattern 0.6.0 src/parser.rs):
# FULL_WILDCARD_REGEXP_VALUE, PartType, PartModifier, Part, Options, and
# parse_pattern_string.
class TestParser < Minitest::Test
  include UrlpatternSuite

  Urlpattern = Ferro::Urlpattern
  Type = Urlpattern::PartType
  Modifier = Urlpattern::PartModifier

  def test_the_full_wildcard_regexp_value_is_the_crates
    assert_equal ".*", Urlpattern::FULL_WILDCARD_REGEXP_VALUE
    assert_predicate Urlpattern::FULL_WILDCARD_REGEXP_VALUE, :frozen?
  end

  def test_a_part_type_is_one_of_the_crates_four_values
    values = %i[FixedText Regexp SegmentWildcard FullWildcard].map { |name| Type.const_get(name) }

    assert_equal values, values.uniq
    assert(values.all? { |value| value.instance_of?(Type) && value.frozen? })
    assert_equal %i[FixedText FullWildcard Regexp SegmentWildcard], Type.constants.sort
    assert_raises(NoMethodError) { Type.new(:Other) }
  end

  def test_a_part_modifier_is_one_of_the_crates_four_values
    values = %i[None Optional ZeroOrMore OneOrMore].map { |name| Modifier.const_get(name) }

    assert_equal values, values.uniq
    assert(values.all? { |value| value.instance_of?(Modifier) && value.frozen? })
    assert_equal %i[None OneOrMore Optional ZeroOrMore], Modifier.constants.sort
    assert_raises(NoMethodError) { Modifier.new(:Other) }
  end

  # The crate's `Display` for PartModifier (src/parser.rs:143-152).
  def test_a_part_modifier_displays_as_the_crate_writes_it
    assert_equal ["", "?", "*", "+"], [Modifier::None, Modifier::Optional, Modifier::ZeroOrMore, Modifier::OneOrMore].map(&:to_s)
  end

  # The crate derives PartialEq and Eq on both, and no Hash, Clone, or
  # Copy (src/parser.rs:106, 115), so a value is equal to itself alone,
  # and no copy of it can be made.
  def test_the_values_are_equal_to_themselves_and_refuse_a_copy
    [Type::FixedText, Type::Regexp, Modifier::None, Modifier::OneOrMore].each do |value|
      assert_equal value, value
      assert_equal 1, { value => 1 }[value]
      expected = "can't copy #{value.class}: urlpattern's #{value.class.name.split('::').last} is not Clone"

      assert_equal expected, assert_raises(TypeError) { value.dup }.message
      assert_equal expected, assert_raises(TypeError) { value.clone }.message
      assert_equal expected, assert_raises(TypeError) { value.clone(freeze: false) }.message
      assert_equal expected, assert_raises(TypeError) { Marshal.dump(value) }.message
    end
    refute_equal Type::FixedText, Type::Regexp
    refute_equal Modifier::None, Modifier::Optional
  end
end
