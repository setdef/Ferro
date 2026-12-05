# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# std's `Error::description` on time 0.3.55's eleven error types
# (src/error/*.rs), which leave the trait's default: std's text. The
# translation table's row for std's `Error` gives each class `description`,
# deprecated, answered by a value time made, and leaves `cause` to Ruby's
# `Exception#cause`. `source` is in test_errors.rb.
class TestStdError < Minitest::Test
  include TimeSuite

  E = Ferro::Time::Error

  DESCRIPTION = "description() is deprecated; use Display"

  private def errors
    parse = assert_raises(E::Parse) { T::Date.parse("x", fd("[year]")) }
    range = assert_raises(E::ComponentRange) { T::Date.from_ordinal_date(0, 367) }
    {
      "Error" => E.new("by hand"),
      "ComponentRange" => range,
      "ConversionRange" => E::ConversionRange.new,
      "DifferentVariant" => E::DifferentVariant.new,
      "IndeterminateOffset" => E::IndeterminateOffset.new,
      "InvalidVariant" => E::InvalidVariant.new,
      "Format::InsufficientTypeInformation" => assert_raises(E::Format) { T::Time::MIDNIGHT.format(fd("[year]")) },
      "Format::ComponentRange" => E::Format::ComponentRange.new("day", true),
      "Format::StdIo" => E::Format::StdIo.new("broken pipe"),
      "InvalidFormatDescription" => assert_raises(E::InvalidFormatDescription) { fd("[foo") },
      "ParseFromDescription" => E::ParseFromDescription::InvalidLiteral.new,
      "TryFromParsed" => E::TryFromParsed::InsufficientInformation.new,
      "Parse" => parse,
      "Parse::TryFromParsed" => E::Parse::TryFromParsed::ComponentRange.new("day", true),
      "Parse::ParseFromDescription" => E::Parse::ParseFromDescription::InvalidLiteral.new,
      "TryFromParsed::ComponentRange" => E::TryFromParsed::ComponentRange.new("day", true),
      "InvalidFormatDescription::Expected" => E::InvalidFormatDescription::Expected.new("a", 1),
    }
  end

  # Asserts that the block warns, as a deprecated method does when Ruby's
  # deprecation warnings are on, with a message matching +pattern+, and
  # says nothing when they are off, and answers the block's value.
  private def assert_deprecated_and_quiet(pattern)
    value = assert_deprecated(pattern) { yield }
    assert_silent { quietly { yield } }
    value
  end

  def test_description_answers_the_text_std_gives_where_an_impl_keeps_the_default
    errors.each do |name, error|
      pattern = /warning: #{Regexp.escape(error.class.name)}#description is deprecated: use the Display impl or to_string\(\)/
      description = assert_deprecated_and_quiet(pattern) { error.description }

      assert_equal DESCRIPTION, description, name
      refute_equal error.message, description, name
    end
  end

  def test_description_answers_a_new_string_that_is_the_callers_own
    error = E::ConversionRange.new
    first = quietly { error.description }

    refute_same first, quietly { error.description }
    refute_predicate first, :frozen?
  end

  def test_description_works_on_a_frozen_error
    assert_equal DESCRIPTION, quietly { E::ConversionRange.new.freeze.description }
  end

  # On an exception class Rust's `cause` is Ruby's own `Exception#cause`,
  # which the gem does not override.
  def test_cause_is_rubys_own
    errors.each_value { |error| assert_equal Exception, error.method(:cause).owner }
  end

  def test_cause_is_the_error_being_handled
    handled = IOError.new("the first")
    error = begin
      begin
        raise handled
      rescue IOError
        raise E::ConversionRange
      end
    rescue E => raised
      raised
    end

    assert_same handled, error.cause
  end

  class SubError < E::ConversionRange
  end

  def test_a_subclass_is_warned_by_its_own_name_and_answers_its_types_text
    assert_deprecated(/warning: TestStdError::SubError#description is deprecated/) do
      assert_equal DESCRIPTION, SubError.new.description
    end
  end
end
