# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# time's deprecated items are bound, and each warns as Ruby warns of a
# deprecated item when its deprecation warnings are on (plan 027,
# decision 1): a constant through deprecate_constant, a method through
# Kernel#warn's deprecated category, which names the caller's line.
class TestDeprecated < Minitest::Test
  include TimeSuite

  def test_convert_holds_the_units_of_unit
    convert = quietly { T::Convert }
    %i[Nanosecond Microsecond Millisecond Second Minute Hour Day Week Unit].each do |name|
      assert_same T::Unit.const_get(name), convert.const_get(name), name
    end
    assert_equal 1_000_000_000, convert::Nanosecond.per(convert::Second)
  end

  def test_convert_is_deprecated
    assert_deprecated(/constant Ferro::Time::Convert is deprecated/) { T::Convert }
  end

  def test_parse_is_parse_borrowed_with_version_1
    description = "[year]-[month repr:short]-[day padding:none]"
    items = quietly { T::FormatDescription.parse(description) }
    assert_equal T::FormatDescription.parse_borrowed(1, description), items
    assert_equal "2026-Mar-7", date(2026, 3, 7).format(items)
    assert_raises(T::Error::InvalidFormatDescription::InvalidComponentName) do
      quietly { T::FormatDescription.parse("[nope]") }
    end
  end

  def test_parse_is_deprecated
    assert_deprecated(/#{Regexp.escape(__FILE__)}:\d+: warning: Ferro::Time::FormatDescription\.parse is deprecated: use `parse_borrowed` with the appropriate version for clarity/) do
      T::FormatDescription.parse("[day]")
    end
  end

  def test_days_in_year_month_takes_its_arguments_in_rusts_order
    assert_equal 29, quietly { T::Util.days_in_year_month(2020, Month::February) }
    assert_raises(TypeError) { quietly { T::Util.days_in_year_month(Month::February, 2020) } }
  end

  def test_days_in_year_month_is_deprecated
    assert_deprecated(/#{Regexp.escape(__FILE__)}:\d+: warning: Ferro::Time::Util\.days_in_year_month is deprecated: use `days_in_month` or `Month::length` instead/) do
      T::Util.days_in_year_month(2019, Month::January)
    end
  end

  # The two variants whose one field is +Infallible+ have no value, so
  # their classes have no instance (plan 027, decision 2), and each sits
  # under its enum's class, where +rescue+ finds it.
  def test_the_infallible_variants_have_no_instances
    [T::Error, T::Error::Parse].each do |enum|
      variant = quietly { enum::UnexpectedTrailingCharacters }
      assert_equal enum, variant.superclass
      %i[new exception allocate].each do |name|
        assert_raises(NoMethodError, "#{variant}.#{name}") { variant.public_send(name) }
      end
      error = assert_raises(TypeError) { raise variant }
      assert_equal "exception class/object expected", error.message
    end
  end

  def test_the_infallible_variants_are_their_own_classes
    refute_same T::Error::ParseFromDescription::UnexpectedTrailingCharacters,
      quietly { T::Error::UnexpectedTrailingCharacters }
    refute_same T::Error::Parse::ParseFromDescription::UnexpectedTrailingCharacters,
      quietly { T::Error::Parse::UnexpectedTrailingCharacters }
  end

  def test_the_infallible_variants_are_deprecated
    assert_deprecated(/constant Ferro::Time::Error::UnexpectedTrailingCharacters is deprecated/) do
      T::Error::UnexpectedTrailingCharacters
    end
    assert_deprecated(/constant Ferro::Time::Error::Parse::UnexpectedTrailingCharacters is deprecated/) do
      T::Error::Parse::UnexpectedTrailingCharacters
    end
  end

  # The variants time still returns keep their own names and warn of
  # nothing.
  def test_the_live_trailing_characters_variants_are_not_deprecated
    deprecated = Warning[:deprecated]
    Warning[:deprecated] = true
    assert_output(nil, "") do
      T::Error::ParseFromDescription::UnexpectedTrailingCharacters.new
      T::Error::Parse::ParseFromDescription::UnexpectedTrailingCharacters.new
    end
  ensure
    Warning[:deprecated] = deprecated
  end
end
