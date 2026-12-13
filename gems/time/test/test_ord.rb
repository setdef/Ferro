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

  # A lower and a higher value of each type, as lambdas that make one on the
  # class they are given, so that a subclass makes the instances. Month is a
  # closed enum, which a subclass makes only through its private `new`.
  SUBCLASS_CASES = {
    T::Date => [
      -> (k) { k.from_calendar_date(2019, Month::January, 1) },
      -> (k) { k.from_calendar_date(2019, Month::January, 2) },
    ],
    T::Month => [-> (k) { k.__send__(:new, 3, :March) }, -> (k) { k.__send__(:new, 4, :April) }],
    T::OffsetDateTime => [-> (k) { k.from_unix_timestamp(0) }, -> (k) { k.from_unix_timestamp(1) }],
    T::PlainDateTime => [
      -> (k) { k.new(T::Date.from_calendar_date(2019, Month::January, 1), T::Time::MIDNIGHT) },
      -> (k) { k.new(T::Date.from_calendar_date(2019, Month::January, 1), T::Time.from_hms(0, 0, 1)) },
    ],
    T::SignedDuration => [-> (k) { k.seconds(1) }, -> (k) { k.seconds(2) }],
    T::Time => [-> (k) { k.from_hms(1, 2, 3) }, -> (k) { k.from_hms(1, 2, 4) }],
    T::Timestamp => [-> (k) { k.new(1, 5) }, -> (k) { k.new(1, 6) }],
    T::UtcDateTime => [-> (k) { k.from_unix_timestamp(0) }, -> (k) { k.from_unix_timestamp(1) }],
    T::UtcOffset => [-> (k) { k.from_hms(1, 0, 0) }, -> (k) { k.from_hms(2, 0, 0) }],
  }.freeze

  # An instance of a subclass is still time's type, and `Ord::max` and
  # `Ord::min` take any value of it.
  SUBCLASS_CASES.each do |type, (low, high)|
    label = type.name.split("::").last.downcase

    define_method(:"test_#{label}_answers_max_and_min_for_a_value_of_any_class") do
      base_low = low.call(type)
      sub_low = low.call(Class.new(type))
      sub_high = high.call(Class.new(type))

      assert_same sub_high, sub_high.max(base_low)
      assert_same base_low, sub_high.min(base_low)
      assert_same sub_high, base_low.max(sub_high)
      assert_same base_low, base_low.min(sub_high)
      assert_same sub_high, sub_low.max(sub_high)
      assert_same sub_low, sub_high.min(sub_low)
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

  # time-core 0.1.9 derives Ord on each unit (src/unit.rs:25), whose one value
  # for each N makes every pair of the same type a tie, and on Unit
  # (src/unit.rs:291), whose variants differ.
  UNITS = Ferro::Time::Unit
  UNIT_NAMES = %i[Nanosecond Microsecond Millisecond Second Minute Hour Day Week].freeze

  UNIT_NAMES.each do |name|
    define_method(:"test_unit_#{name.downcase}_answers_max_to_the_argument_and_min_to_the_receiver_on_a_tie") do
      first = UNITS.const_get(name)[60]
      second = UNITS.const_get(name)[60]

      assert_equal first, second
      refute_same first, second
      assert_same second, first.max(second)
      assert_same first, first.min(second)
      assert_same UNITS.const_get(name), UNITS.const_get(name).max(UNITS.const_get(name))
    end
  end

  def test_unit_variants_answer_the_greater_or_lesser_one
    second = UNITS::Unit::Second
    minute = UNITS::Unit::Minute

    assert_same minute, second.max(minute)
    assert_same minute, minute.max(second)
    assert_same second, second.min(minute)
    assert_same second, minute.min(second)
  end

  def test_unit_variants_of_one_n_answer_max_to_the_argument_and_min_to_the_receiver_on_a_tie
    first = UNITS::Unit::Day[7]
    second = UNITS::Unit::Day[7]

    refute_same first, second
    assert_same second, first.max(second)
    assert_same first, first.min(second)
  end

  def test_units_of_other_types_are_refused_as_rust_names_them_different_types
    error = assert_raises(TypeError) { UNITS::Second.max(UNITS::Minute) }
    assert_equal "wrong argument type Minute (expected Second)", error.message
    assert_equal "wrong argument type Second<60> (expected Second)", assert_raises(TypeError) { UNITS::Second.min(UNITS::Second[60]) }.message
    assert_equal "wrong argument type Second (expected Second<60>)", assert_raises(TypeError) { UNITS::Second[60].max(UNITS::Second) }.message
    assert_equal "wrong argument type Minute<60> (expected Second<60>)", assert_raises(TypeError) { UNITS::Second[60].min(UNITS::Minute[60]) }.message
    assert_equal "wrong argument type Integer (expected Second)", assert_raises(TypeError) { UNITS::Second.max(1) }.message
  end

  def test_a_variant_refuses_other_ns_and_the_unit_it_equals
    assert_equal "wrong argument type Unit<2> (expected Unit)", assert_raises(TypeError) { UNITS::Unit::Second.max(UNITS::Unit::Minute[2]) }.message
    assert_equal "wrong argument type Unit (expected Unit<2>)", assert_raises(TypeError) { UNITS::Unit::Second[2].min(UNITS::Unit::Minute) }.message
    assert_equal UNITS::Unit::Second, UNITS::Second
    assert_equal "wrong argument type Second (expected Unit)", assert_raises(TypeError) { UNITS::Unit::Second.max(UNITS::Second) }.message
    assert_equal "wrong argument type Unit (expected Second)", assert_raises(TypeError) { UNITS::Second.min(UNITS::Unit::Second) }.message
    assert_equal "wrong argument type NilClass (expected Unit)", assert_raises(TypeError) { UNITS::Unit::Second.min(nil) }.message
  end
end
