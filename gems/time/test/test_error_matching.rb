# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# A variant with named fields is matched in Rust by name, as in
# `InvalidModifier { value, index, .. }`, so its class answers
# `deconstruct_keys` with the crate's field names, in the crate's order, and
# has no `deconstruct`, since Rust's pattern with names has no position
# (docs/contributors/design/translation.md; time 0.3.55
# src/error/invalid_format_description.rs:11-84,
# src/format_description/well_known/iso8601.rs:125-144).
class TestErrorMatching < Minitest::Test
  include TimeSuite

  IFD = Ferro::Time::Error::InvalidFormatDescription
  TimePrecision = Iso8601::TimePrecision

  # Each variant with the fields it holds, as time names them, in order.
  VARIANTS = {
    IFD::UnclosedOpeningBracket => { index: 1 },
    IFD::InvalidComponentName => { name: "foo", index: 2 },
    IFD::InvalidModifier => { value: "bar", index: 3 },
    IFD::MissingComponentName => { index: 4 },
    IFD::MissingRequiredModifier => { name: "repr", index: 5 },
    IFD::Expected => { what: "a bracket", index: 6 },
    IFD::NotSupported => { what: "x", context: "y", index: 7 },
    IFD::DuplicateModifier => { name: "padding", index: 8 },
    IFD::InvalidModifierCombination => { modifier: "case_sensitive", context: "for numerical month", index: 9 },
  }.freeze

  def test_every_variant_with_named_fields_is_listed
    found = IFD.constants(false).map { |name| IFD.const_get(name, false) }.select { |value| value.is_a?(Class) }
    assert_equal found.sort_by(&:name), VARIANTS.keys.sort_by(&:name)
  end

  def test_a_variant_answers_its_fields_by_the_crate_s_names
    VARIANTS.each do |klass, fields|
      error = klass.new(*fields.values)

      assert_equal fields, error.deconstruct_keys(nil), klass.name
      assert_equal fields.keys, error.deconstruct_keys(nil).keys, klass.name
      assert_equal fields, error.deconstruct_keys(fields.keys), klass.name
      assert_equal fields, error.deconstruct_keys([:index]), "#{klass.name} answers every field"
      fields.each { |name, value| assert_equal value, error.public_send(name), "#{klass.name}##{name}" }
    end
  end

  def test_a_variant_matches_by_name_as_rust_matches_it
    case IFD::InvalidModifierCombination.new("a", "b", 3)
    in IFD::InvalidModifierCombination(modifier:, context:, index:)
      assert_equal ["a", "b", 3], [modifier, context, index]
    end
    case IFD::UnclosedOpeningBracket.new(0)
    in IFD::UnclosedOpeningBracket(index: 0)
      pass
    end
    matched = case IFD::Expected.new("x", 1)
    in IFD::MissingComponentName(index:) then :wrong
    in IFD::Expected(what:) then what
    end
    assert_equal "x", matched
  end

  def test_a_variant_has_no_position_for_a_named_field
    VARIANTS.each_key do |klass|
      refute_respond_to klass.new(*VARIANTS.fetch(klass).values), :deconstruct, klass.name
      refute_respond_to klass.new(*VARIANTS.fetch(klass).values), :to_a, klass.name
    end
  end

  # TimePrecision's variants are Data, which names each member in its reader and
  # deconstruct_keys, as the crate's `Hour { decimal_digits }` does.
  def test_a_time_precision_matches_by_name
    [TimePrecision::Hour, TimePrecision::Minute, TimePrecision::Second].each do |klass|
      precision = klass.new(decimal_digits: 3)

      assert_equal({ decimal_digits: 3 }, precision.deconstruct_keys(nil), klass.name)
      assert_equal 3, precision.decimal_digits
      matched = case precision
      in { decimal_digits: } then decimal_digits
      end
      assert_equal 3, matched
    end
  end
end
