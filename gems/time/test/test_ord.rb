# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# core's `Ord::max` and `Ord::min` on every type of time 0.3.55 that
# implements `Ord`: one of the two objects, and on a tie `max` answers its
# argument and `min` its receiver, where `[a, b].max` and `[a, b].min`
# answer the first.
class TestOrd < Minitest::Test
  include TimeSuite

  JANUARY_FIRST = -> { T::Date.from_calendar_date(2019, Month::January, 1) }

  # Each type with a lower value, a higher one, and two equal values built
  # apart, so that an answer's identity says which one it is.
  CASES = {
    T::Date => [JANUARY_FIRST, -> { T::Date.from_calendar_date(2019, Month::January, 2) }],
    T::Month => [-> { Month::March }, -> { Month::April }],
    T::OffsetDateTime => [-> { T::OffsetDateTime.from_unix_timestamp(0) }, -> { T::OffsetDateTime.from_unix_timestamp(1) }],
    T::PlainDateTime => [
      -> { T::PlainDateTime.new(JANUARY_FIRST.call, T::Time::MIDNIGHT) },
      -> { T::PlainDateTime.new(JANUARY_FIRST.call, T::Time.from_hms(0, 0, 1)) },
],
    T::SignedDuration => [-> { Duration.seconds(1) }, -> { Duration.seconds(2) }],
    T::Time => [-> { T::Time.from_hms(1, 2, 3) }, -> { T::Time.from_hms(1, 2, 4) }],
    T::Timestamp => [-> { T::Timestamp.new(1, 5) }, -> { T::Timestamp.new(1, 6) }],
    T::UtcDateTime => [-> { T::UtcDateTime.from_unix_timestamp(0) }, -> { T::UtcDateTime.from_unix_timestamp(1) }],
    T::UtcOffset => [-> { T::UtcOffset.from_hms(1, 0, 0) }, -> { T::UtcOffset.from_hms(2, 0, 0) }],
  }.freeze

  CASES.each do |type, (low, high)|
    label = type.name.split("::").last.downcase

    define_method(:"test_#{label}_answers_the_greater_or_lesser_object") do
      low_value = low.call
      high_value = high.call

      assert_same high_value, low_value.max(high_value)
      assert_same high_value, high_value.max(low_value)
      assert_same low_value, low_value.min(high_value)
      assert_same low_value, high_value.min(low_value)
    end

    define_method(:"test_#{label}_answers_max_to_the_argument_and_min_to_the_receiver_on_a_tie") do
      first = low.call
      second = low.call

      assert_equal first, second
      refute_same first, second if type != T::Month
      assert_same second, first.max(second)
      assert_same first, first.min(second)
    end

    define_method(:"test_#{label}_refuses_another_class") do
      value = low.call
      error = assert_raises(TypeError) { value.max(1) }

      assert_equal "wrong argument type Integer (expected #{type})", error.message
      assert_raises(TypeError) { value.min(nil) }
    end
  end

  # time 0.3.55 src/offset_date_time.rs:43-63: values compare as instants, so
  # 12:00 at +00:00 and 13:00 at +01:00 are equal though they differ.
  def test_offset_date_times_equal_across_offsets_answer_as_ord_does
    date = T::Date.from_calendar_date(2019, Month::January, 1)
    utc = T::OffsetDateTime.new_utc(date, T::Time.from_hms(12, 0, 0))
    plus_one = utc.to_offset(T::UtcOffset.from_hms(1, 0, 0))

    assert_equal 13, plus_one.hour
    assert_equal utc, plus_one
    assert_same plus_one, utc.max(plus_one)
    assert_same utc, utc.min(plus_one)
    assert_same utc, plus_one.max(utc)
    assert_same plus_one, plus_one.min(utc)
    assert_same utc, [utc, plus_one].max
    assert_same utc, [utc, plus_one].min
  end

  # `Ord::max` takes a value of its own type: the types `<=>` compares
  # across, by `PartialOrd<Other>`, are not accepted.
  def test_a_type_refuses_the_types_it_compares_with
    instant = T::UtcDateTime.from_unix_timestamp(0)

    assert_raises(TypeError) { instant.max(T::OffsetDateTime.from_unix_timestamp(1)) }
    assert_raises(TypeError) { instant.min(T::Timestamp.new(1, 0)) }
    assert_raises(TypeError) { T::OffsetDateTime.from_unix_timestamp(0).max(instant) }
    assert_raises(TypeError) { T::Timestamp.new(0, 0).max(instant) }
    assert_raises(TypeError) { Duration.seconds(1).max(2) }
    assert_raises(TypeError) { Duration.seconds(1).min(::Time.at(0)) }
  end
end
