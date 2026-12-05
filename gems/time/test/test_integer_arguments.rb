# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# Where time takes one of Rust's integer types, Rust's compiler refuses a
# float, so the gem refuses a Float or a Rational with TypeError rather
# than cut it toward zero (docs/contributors/design/gems/time.md,
# "Numbers"). Each row reaches one native conversion of an integer
# argument.
class TestIntegerArguments < Minitest::Test
  include TimeSuite

  P = Ferro::Time::Parsing::Parsed

  PARSED_INTEGERS = %i[
    year
    year_last_two
    iso_year
    iso_year_last_two
    sunday_week_number
    monday_week_number
    iso_week_number
    ordinal
    day
    hour_24
    hour_12
    minute
    second
    subsecond
    offset_hour
    offset_minute_signed
    offset_second_signed
    unix_timestamp_nanos
  ].freeze

  private def calls
    day = date(2019, 1, 1)
    plain = day.with_hms(1, 2, 3)
    instants = [day, plain, plain.as_utc, plain.assume_offset(offset(1)), T::Timestamp.new(0, 0)]
    clocks = [clock(1, 2, 3), *instants.drop(1)]
    duration = Duration.seconds(1)
    calls = {
      "Month.try_from" => -> (x) { Month.try_from(x) },
      "Month#length" => -> (x) { Month::January.length(x) },
      "Month#nth_next" => -> (x) { Month::January.nth_next(x) },
      "Month#nth_prev" => -> (x) { Month::January.nth_prev(x) },
      "Weekday#nth_next" => -> (x) { Weekday::Monday.nth_next(x) },
      "Weekday#nth_prev" => -> (x) { Weekday::Monday.nth_prev(x) },
      "UtcOffset.from_hms hours" => -> (x) { T::UtcOffset.from_hms(x, 0, 0) },
      "UtcOffset.from_hms minutes" => -> (x) { T::UtcOffset.from_hms(0, x, 0) },
      "UtcOffset.from_hms seconds" => -> (x) { T::UtcOffset.from_hms(0, 0, x) },
      "UtcOffset.from_whole_seconds" => -> (x) { T::UtcOffset.from_whole_seconds(x) },
      "Timestamp.new seconds" => -> (x) { T::Timestamp.new(x, 0) },
      "Timestamp.new nanoseconds" => -> (x) { T::Timestamp.new(0, x) },
      "Time.from_hms hour" => -> (x) { T::Time.from_hms(x, 0, 0) },
      "Time.from_hms minute" => -> (x) { T::Time.from_hms(0, x, 0) },
      "Time.from_hms second" => -> (x) { T::Time.from_hms(0, 0, x) },
      "Time.from_hms_milli" => -> (x) { T::Time.from_hms_milli(0, 0, 0, x) },
      "Time.from_hms_micro" => -> (x) { T::Time.from_hms_micro(0, 0, 0, x) },
      "Time.from_hms_nano" => -> (x) { T::Time.from_hms_nano(0, 0, 0, x) },
      "Date#with_hms hour" => -> (x) { day.with_hms(x, 0, 0) },
      "Date#with_hms minute" => -> (x) { day.with_hms(0, x, 0) },
      "Date#with_hms second" => -> (x) { day.with_hms(0, 0, x) },
      "Date#with_hms_milli" => -> (x) { day.with_hms_milli(0, 0, 0, x) },
      "Date#with_hms_micro" => -> (x) { day.with_hms_micro(0, 0, 0, x) },
      "Date#with_hms_nano" => -> (x) { day.with_hms_nano(0, 0, 0, x) },
      "FormatDescription.parse_borrowed 1" => -> (x) { T::FormatDescription.parse_borrowed(x, "[year]") },
      "FormatDescription.parse_owned 1" => -> (x) { T::FormatDescription.parse_owned(x, "[year]") },
      "FormatDescription.parse_borrowed 3" => -> (x) { T::FormatDescription.parse_borrowed(x + 2, "[year]") },
      "FormatDescription.parse_owned 3" => -> (x) { T::FormatDescription.parse_owned(x + 2, "[year]") },
      "Date.from_calendar_date year" => -> (x) { T::Date.from_calendar_date(x, Month::January, 1) },
      "Date.from_calendar_date day" => -> (x) { T::Date.from_calendar_date(2019, Month::January, x) },
      "Date.from_ordinal_date year" => -> (x) { T::Date.from_ordinal_date(x, 1) },
      "Date.from_ordinal_date ordinal" => -> (x) { T::Date.from_ordinal_date(2019, x) },
      "Date.from_iso_week_date year" => -> (x) { T::Date.from_iso_week_date(x, 1, Weekday::Monday) },
      "Date.from_iso_week_date week" => -> (x) { T::Date.from_iso_week_date(2019, x, Weekday::Monday) },
      "Date.from_julian_day" => -> (x) { T::Date.from_julian_day(x) },
      "Date#nth_next_occurrence" => -> (x) { day.nth_next_occurrence(Weekday::Monday, x) },
      "Date#nth_prev_occurrence" => -> (x) { day.nth_prev_occurrence(Weekday::Monday, x) },
      "DateIter#nth" => -> (x) { T::Iter::DateIter.new(day, day + (86_400 * 5)).nth(x) },
      "DateIter#nth_back" => -> (x) { T::Iter::DateIter.new(day, day + (86_400 * 5)).nth_back(x) },
      "MonthIter#nth" => -> (x) { Month.iter_from(Month::January).nth(x) },
      "WeekdayIter#nth" => -> (x) { Weekday.iter_from(Weekday::Monday).nth(x) },
      "Rev#nth" => -> (x) { Month.iter_from(Month::January).rev.nth(x) },
      "Util.is_leap_year" => -> (x) { T::Util.is_leap_year(x) },
      "Util.days_in_year" => -> (x) { T::Util.days_in_year(x) },
      "Util.weeks_in_year" => -> (x) { T::Util.weeks_in_year(x) },
      "Util.days_in_month" => -> (x) { T::Util.days_in_month(Month::January, x) },
      "Util.days_in_year_month" => -> (x) { quietly { T::Util.days_in_year_month(x, Month::January) } },
      "SignedDuration.new seconds" => -> (x) { Duration.new(x, 0) },
      "SignedDuration.new nanoseconds" => -> (x) { Duration.new(0, x) },
      "SignedDuration#checked_mul" => -> (x) { duration.checked_mul(x) },
      "SignedDuration#checked_div" => -> (x) { duration.checked_div(x) },
      "SignedDuration#saturating_mul" => -> (x) { duration.saturating_mul(x) },
      "SignedDuration#to_s" => -> (x) { duration.to_s(x) },
      "Parsed#set_year_century" => -> (x) { P.new.set_year_century(x, false) },
      "Parsed#set_iso_year_century" => -> (x) { P.new.set_iso_year_century(x, false) },
      "Parsed#with_year_century" => -> (x) { P.new.with_year_century(x, false) },
      "Parsed#with_iso_year_century" => -> (x) { P.new.with_iso_year_century(x, false) },
    }
    %i[from_seconds from_milliseconds from_microseconds from_nanoseconds].each do |name|
      calls["Timestamp.#{name}"] = -> (x) { T::Timestamp.public_send(name, x) }
    end
    [T::UtcDateTime, T::OffsetDateTime].product(%i[from_unix_timestamp from_unix_timestamp_nanos]).each do |klass, name|
      calls["#{klass}.#{name}"] = -> (x) { klass.public_send(name, x) }
    end
    instants.product(%i[replace_year replace_day replace_ordinal]).each do |value, name|
      calls["#{value.class}##{name}"] = -> (x) { value.public_send(name, x) }
    end
    names = %i[replace_hour replace_minute replace_second replace_millisecond replace_microsecond replace_nanosecond]
    clocks.product(names).each do |value, name|
      calls["#{value.class}##{name}"] = -> (x) { value.public_send(name, x) }
    end
    %i[weeks days hours minutes seconds milliseconds microseconds nanoseconds nanoseconds_i128].each do |name|
      calls["SignedDuration.#{name}"] = -> (x) { Duration.public_send(name, x) }
    end
    PARSED_INTEGERS.each do |name|
      calls["Parsed#set_#{name}"] = -> (x) { P.new.public_send(:"set_#{name}", x) }
      calls["Parsed#with_#{name}"] = -> (x) { P.new.public_send(:"with_#{name}", x) }
    end
    calls
  end

  def test_an_integer_argument_refuses_a_float
    calls.each do |name, call|
      error = assert_raises(TypeError, name) { call.call(1.5) }
      assert_equal "no implicit conversion of Float into Integer", error.message, name
    end
  end

  def test_an_integer_argument_refuses_a_rational
    calls.each do |name, call|
      error = assert_raises(TypeError, name) { call.call(3r / 2) }
      assert_equal "no implicit conversion of Rational into Integer", error.message, name
    end
  end

  # The rows stand for what they test: each takes the Integer the Float
  # would have been cut to.
  def test_each_call_takes_an_integer
    calls.each do |name, call|
      call.call(1)
    rescue Ferro::Time::Error => e
      flunk "#{name} raised #{e.class}: #{e.message}" unless e.is_a?(Ferro::Time::Error::ComponentRange)
    end
  end
end
