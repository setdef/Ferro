# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# time's deprecated items are bound, and each warns as Ruby warns of a
# deprecated item when its deprecation warnings are on
# (docs/contributors/design/gems/time.md, "Deprecated items"): a constant
# through deprecate_constant, a method through Kernel#warn's deprecated
# category, which names the caller's line.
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

  # Version 1 escapes "[" as "[[", where versions 2 and 3 take a
  # backslash (format_description/parse/lexer_ast.rs:339-345), so only
  # version 1 reads this description.
  def test_parse_reads_version_1_s_escape
    assert_equal "a[b", date(2026, 3, 7).format(quietly { T::FormatDescription.parse("a[[b") })
    assert_raises(T::Error::InvalidFormatDescription) { T::FormatDescription.parse_borrowed(2, "a[[b") }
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
  # their classes have no instance (docs/contributors/design/gems/time.md,
  # "Variants no value can have"), and each sits under its enum's class, where
  # +rescue+ finds it.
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

  FD = Ferro::Time::FormatDescription
  B = FD::BorrowedFormatItem
  O = FD::OwnedFormatItem
  C = FD::Component
  M = FD::Modifier

  def test_the_deprecated_format_items_are_deprecated
    {
      B => %i[Literal],
      O => %i[Literal],
      C => %i[Month Weekday WeekNumber Hour UnixTimestamp Year],
      M => %i[
        MonthRepr
        Month
        WeekdayRepr
        Weekday
        WeekNumberRepr
        WeekNumber
        YearRepr
        YearRange
        Year
        Hour
        UnixTimestampPrecision
        UnixTimestamp
      ],
    }.each do |owner, names|
      names.each do |name|
        assert_deprecated(/constant #{owner}::#{name} is deprecated/) { owner.const_get(name) }
      end
    end
  end

  # Building, formatting, and reading back a description of current items
  # names nothing deprecated.
  def test_the_current_format_items_warn_of_nothing
    deprecated = Warning[:deprecated]
    Warning[:deprecated] = true
    assert_output(nil, "") do
      M::Day.default.with_padding(M::Padding::Space)
      FD.parse_owned(1, "[year] [month repr:short]").debug
      date(2021, 2, 3).format(B::StringLiteral.new("x"))
    end
  ensure
    Warning[:deprecated] = deprecated
  end

  # time keeps its deprecated components working
  # (format_description/component.rs:87-123).
  def test_deprecated_components_format_as_time_formats_them
    day = date(2021, 2, 3)
    quietly do
      month = C::Month.new(M::Month.default.with_repr(M::MonthRepr::Long))
      assert_equal "February", day.format(B::Component.new(month))
      year = C::Year.new(M::Year.default.with_repr(M::YearRepr::LastTwo).with_iso_week_based(true))
      assert_equal "21", day.format(O::Component.new(year))
      weekday = C::Weekday.new(M::Weekday.default.with_repr(M::WeekdayRepr::Monday).with_one_indexed(false))
      assert_equal "2", day.format(B::Component.new(weekday))
      hour = C::Hour.new(M::Hour.default.with_is_12_hour_clock(true).with_padding(M::Padding::None))
      assert_equal "1", clock(13, 0).format(B::Component.new(hour))
      stamp = C::UnixTimestamp.new(M::UnixTimestamp.default.with_precision(M::UnixTimestampPrecision::Millisecond))
      assert_equal "1000", T::OffsetDateTime::UNIX_EPOCH.replace_second(1).format(B::Component.new(stamp))
      week = C::WeekNumber.new(M::WeekNumber.default.with_repr(M::WeekNumberRepr::Sunday))
      assert_equal "05", day.format(B::Component.new(week))
      assert_equal "Year(Year { padding: Zero, repr: LastTwo, range: Extended, iso_week_based: true, sign_is_mandatory: false })",
        year.debug
      assert_equal "Extended", M::YearRange::Extended.debug
      assert_same M::YearRange::Extended, M::YearRange.default
      assert_same M::YearRepr::Full, M::Year.default.repr
    end
  end

  def test_deprecated_components_parse_as_time_parses_them
    quietly do
      items = [
        B::Component.new(C::Year.new(M::Year.default)),
        B::StringLiteral.new("-"),
        B::Component.new(C::Month.new(M::Month.default.with_repr(M::MonthRepr::Short))),
        B::StringLiteral.new("-"),
        B::Component.new(C::Day.new(M::Day.default)),
      ]
      assert_equal date(2021, 2, 3), T::Date.parse("2021-Feb-03", items)
    end
  end

  def test_a_deprecated_component_takes_only_its_own_modifier
    quietly do
      assert_raises(TypeError) { C::Hour.new(M::Hour24.default) }
      assert_raises(TypeError) { C::Hour24.new(M::Hour.default) }
      assert_raises(TypeError) { M::Month.default.with_repr(M::Padding::Zero) }
    end
  end

  # time's PartialEq between a Literal and a StringLiteral compares bytes
  # (borrowed_format_item.rs:59-78, owned_format_item.rs:57-76).
  def test_a_literal_of_bytes_equals_the_text_of_the_same_bytes
    quietly do
      assert_equal B::StringLiteral.new("ab"), B::Literal.new("ab")
      assert_equal B::Literal.new("ab"), B::StringLiteral.new("ab")
      assert_equal O::Literal.new("é"), O::StringLiteral.new("é")
      assert_equal O::StringLiteral.new("é"), O::Literal.new("é")
      refute_equal B::Literal.new("ab"), O::StringLiteral.new("ab")
      refute_equal B::Literal.new("ab"), B::StringLiteral.new("abc")
      refute B::Literal.new("ab").eql?(B::StringLiteral.new("ab")), "eql? stays strict"
      bytes = B::Literal.new("ab").to_a.first
      assert_equal Encoding::BINARY, bytes.encoding
      assert_predicate bytes, :frozen?
      assert_raises(TypeError) { B::Literal.new(1) }
    end
  end

  def test_a_literal_that_is_not_utf8_formats_as_time_formats_it
    quietly do
      literal = O::Literal.new("a\xFFb".b)
      assert_equal "a\u{FFFD}b", T::Date::MIN.format(literal)
      assert_equal "a\u{FFFD}b", literal.debug
      out = +""
      T::Date::MIN.format_into(out, literal)
      assert_equal "a\xFFb".b, out.b
      assert_equal O::Literal.new("a\xFFb".b), O.from(B::Literal.new("a\xFFb".b))
      assert_raises(T::Error::DifferentVariant) { C.try_from(literal) }
    end
  end

  def test_a_literal_parses_its_bytes
    quietly do
      items = [B::Literal.new("at "), B::Component.new(C::Hour24.new(M::Hour24.default))]
      assert_equal 7, T::Parsing::Parsed.new.tap { |parsed| parsed.parse_items("at 07", items) }.hour_24
      assert_raises(T::Error::ParseFromDescription::InvalidLiteral) { T::Parsing::Parsed.new.parse_items("on 07", items) }
    end
  end
end
