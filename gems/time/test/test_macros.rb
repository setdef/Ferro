# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# time's macros as module functions of Ferro::Time, run by time-macros'
# own parsers (doc/contributors/design/gems/time.md, "Macros"). The
# extension's Rust tests pin every refusal time's compile-fail tests
# expect; these pin what Ruby sees.
class TestMacros < Minitest::Test
  include TimeSuite

  #--
  # SPDX-SnippetBegin
  # SPDX-License-Identifier: MIT OR Apache-2.0
  # SPDX-SnippetCopyrightText: Jacob Pratt et al.
  # SPDX-SnippetComment: ported from time 0.3.55's src/macros.rs examples
  #   and tests/integration/macros.rs
  #++

  def test_date
    assert_equal T::Date.from_iso_week_date(2020, 1, T::Weekday::Wednesday), T.date("2020-W01-3")
    assert_equal T::Date.from_ordinal_date(2020, 1), T.date("2020-001")
    assert_equal T::Date.from_calendar_date(2020, Month::January, 1), T.date("2020-01-01")
  end

  # <tt>macros.rs:343-349</tt>, +date_coverage+.
  def test_date_coverage
    assert_equal T::Date.from_ordinal_date(2000, 1), T.date("2000-001")
    assert_equal T::Date.from_ordinal_date(2018, 365), T.date("2019-W01-1")
    assert_equal T::Date.from_ordinal_date(2022, 1), T.date("2021-W52-6")
    assert_equal T::Date.from_ordinal_date(2021, 239), T.date("2021-W34-5")
  end

  def test_datetime
    midnight = T::Date.from_calendar_date(2020, Month::January, 1).midnight
    assert_equal midnight, T.datetime("2020-01-01 0:00")
    assert_equal midnight.assume_utc, T.datetime("2020-01-01 0:00 UTC")
    assert_equal midnight.assume_offset(T::UtcOffset.from_hms(-1, 0, 0)), T.datetime("2020-01-01 0:00 -1")
    assert_instance_of T::PlainDateTime, T.datetime("2020-01-01 0:00")
    assert_instance_of T::OffsetDateTime, T.datetime("2020-01-01 0:00 -1")
  end

  def test_offset
    {
      "UTC" => [0, 0, 0],
      "utc" => [0, 0, 0],
      "+0" => [0, 0, 0],
      "+1" => [1, 0, 0],
      "-1" => [-1, 0, 0],
      "+1:30" => [1, 30, 0],
      "-1:30" => [-1, -30, 0],
      "+1:30:59" => [1, 30, 59],
      "-1:30:59" => [-1, -30, -59],
      "+23:59:59" => [23, 59, 59],
      "-23:59:59" => [-23, -59, -59],
    }.each do |input, hms|
      assert_equal T::UtcOffset.from_hms(*hms), T.offset(input), input
    end
  end

  def test_time
    {
      "0:00" => [0, 0, 0, 0],
      "1:02:03" => [1, 2, 3, 0],
      "1:02:03.004_005_006" => [1, 2, 3, 4_005_006],
      "12:00 am" => [0, 0, 0, 0],
      "1:02:03 am" => [1, 2, 3, 0],
      "1:02:03.004_005_006 am" => [1, 2, 3, 4_005_006],
      "12 pm" => [12, 0, 0, 0],
      "12:00 pm" => [12, 0, 0, 0],
      "1:02:03 pm" => [13, 2, 3, 0],
      "1:02:03.004_005_006 pm" => [13, 2, 3, 4_005_006],
    }.each do |input, hmsn|
      assert_equal T::Time.from_hms_nano(*hmsn), T.time(input), input
    end
  end

  # <tt>macros.rs:351-355</tt>, +time_coverage+.
  def test_time_coverage
    assert_equal T::Time::MIDNIGHT, T.time("12 AM")
    assert_equal T::Time.from_hms(12, 0, 0), T.time("12 PM")
  end

  def test_timestamp
    assert_equal T::Timestamp::UNIX_EPOCH, T.timestamp("0")
    assert_equal T::Timestamp::UNIX_EPOCH, T.timestamp("1970-01-01 0:00")
    assert_equal T::Timestamp.new(1_234_567_890, 0), T.timestamp("1_234_567_890")
    assert_equal T::Timestamp.new(1_546_398_245, 1), T.timestamp("1_546_398_245.000_000_001")
    assert_equal T::Timestamp.new(-2, 500_000_000), T.timestamp("-1.500")
  end

  def test_utc_datetime
    expected = T::Date.from_calendar_date(2020, Month::January, 1).midnight.as_utc
    assert_equal expected, T.utc_datetime("2020-01-01 0:00")
  end

  #--
  # SPDX-SnippetEnd
  #++

  # What rustc refuses at compile time raises ArgumentError with its text.
  def test_a_refusal_is_an_argument_error_with_time_macros_text
    {
      -> { T.date("2021-02-29") } => "invalid component: day was 29",
      -> { T.time("24:00") } => "invalid component: hour was 24",
      -> { T.offset("") } => "missing component: sign",
      -> { T.datetime("2021-001 0:00 UTC x") } => "unexpected token: x",
      -> { T.utc_datetime("2021-001 0:00 UTC") } => "unexpected token: UTC",
      -> { T.timestamp("x") } => "unexpected token: x",
    }.each do |call, message|
      error = assert_raises(ArgumentError) { call.call }
      assert_equal message, error.message
    end
  end

  def test_input_rust_cannot_lex_is_an_argument_error
    error = assert_raises(ArgumentError) { T.date("2021-01-01 )") }
    assert_equal "cannot parse string into token stream", error.message
  end

  def test_the_input_is_a_string
    error = assert_raises(TypeError) { T.date(20_200_101) }
    assert_equal "no implicit conversion of Integer into String", error.message
  end

  # time-macros 0.2.32 subtracts a time's nanoseconds from a billion for a
  # year before 1970 without moving the second back (src/utc_datetime.rs,
  # to_timestamp). With a fraction that gives the instant rustc's build of
  # time's timestamp! gives, 1969-12-31 23:59:59.25 as -0.25; with none, a
  # billion nanoseconds, which rustc refuses as it evaluates the constant.
  def test_timestamp_before_1970_answers_as_time_macros_does
    assert_equal "-0.25", T.timestamp("1969-12-31 23:59:59.25").to_s
    assert_equal "-302443199.5", T.timestamp("1960-06-01 12:00:00.5").to_s
    error = assert_raises(ArgumentError) { T.timestamp("1969-12-31 23:59:59") }
    assert_equal "`assume` called with `false`", error.message
  end
end
