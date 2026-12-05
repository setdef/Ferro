# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# time's macros as module functions of Ferro::Time, run by time-macros'
# own parsers (docs/contributors/design/gems/time.md, "Macros"). The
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

  FD = T::FormatDescription
  M = FD::Modifier
  C = FD::Component
  B = FD::BorrowedFormatItem
  YEAR = LARGE_DATES ? C::CalendarYearFullExtendedRange : C::CalendarYearFullStandardRange

  private def literal(text)
    B::StringLiteral.new(text)
  end

  # <tt>macros.rs:12-31</tt>, +nontrivial_string+: a byte string is a
  # binary String, and its bytes, being UTF-8, a string literal.
  def test_nontrivial_string
    assert_empty T.format_description("")
    assert_empty T.format_description("".b)
    assert_equal [literal("foobar\n\r\t\\\"'\0 NN NN")], T.format_description("foobar\n\r\t\\\"'\0 NN NN")
    assert_equal [literal("foobar\n\r\t\\\"'\0 NN")], T.format_description("foobar\n\r\t\\\"'\0 NN".b)
  end

  # <tt>macros.rs:33-47</tt>, +format_description_version+.
  def test_format_description_version
    assert_equal [literal("[")], T.format_description("[[", version: 1)
    assert_equal [literal("\\\\")], T.format_description("\\\\", version: 1)
    assert_equal [literal("\\")], T.format_description("\\\\", version: 2)
  end

  # <tt>macros.rs:49-70</tt>, +nested_v1+.
  def test_nested_v1
    assert_equal [B::Optional.new(literal("["))], T.format_description("[optional [[[]]", version: 1)
    assert_equal [B::Optional.new(literal(" [ "))], T.format_description("[optional [ [[ ]]", version: 1)
    assert_equal [B::First.new([literal("a"), literal("[")])], T.format_description("[first [a][[[]]", version: 1)
  end

  # <tt>macros.rs:72-105</tt>, +optional+.
  def test_optional
    year = B::Component.new(YEAR.new(M.const_get(YEAR.name.split("::").last).default))
    assert_equal [B::Optional.new(B::Compound.new([literal(":"), year]))],
      T.format_description("[optional [:[year]]]", version: 2)
    assert_equal [B::Optional.new(year)], T.format_description("[optional [[year]]]", version: 2)
    assert_equal [B::Optional.new(literal("["))], T.format_description('[optional [\[]]', version: 2)
    assert_equal [B::Optional.new(literal(" [ "))], T.format_description('[optional [ \[ ]]', version: 2)
  end

  # <tt>macros.rs:107-159</tt>, +first+.
  def test_first
    assert_equal [literal("a")], T.format_description("[first [a]]", version: 2)
    assert_equal [B::First.new([literal("a"), literal("b")])], T.format_description("[first [a] [b]]", version: 2)
    assert_equal [B::First.new([literal("a"), literal("b")])], T.format_description("[first [a][b]]", version: 2)
    assert_equal [B::First.new([literal("a"), literal("[")])], T.format_description('[first [a][\[]]', version: 2)
    assert_equal [B::First.new([literal("a"), literal("[[")])], T.format_description('[first [a][\[\[]]', version: 2)
    period = -> (upper) { B::Component.new(C::Period.new(M::Period.default.with_is_uppercase(upper).with_case_sensitive(true))) }
    assert_equal [B::First.new([period.call(true), period.call(false)])],
      T.format_description("[first [[period case:upper]] [[period case:lower]] ]", version: 2)
  end

  # <tt>macros.rs:161-213</tt>, +backslash_escape+.
  def test_backslash_escape
    assert_equal [B::Optional.new(literal("]"))], T.format_description('[optional [\]]]', version: 2)
    assert_equal [B::Optional.new(literal("["))], T.format_description('[optional [\[]]', version: 2)
    assert_equal [B::Optional.new(literal("\\"))], T.format_description('[optional [\\\\]]', version: 2)
    assert_equal [literal("\\")], T.format_description("\\\\", version: 2)
    assert_equal [literal("[")], T.format_description('\[', version: 2)
    assert_equal [literal("]")], T.format_description('\]', version: 2)
    assert_equal [literal("foo\\")], T.format_description("foo\\\\", version: 2)
  end

  # <tt>macros.rs:215-340</tt>, +format_description_coverage+.
  def test_format_description_coverage
    paddings = [M::Padding::Space, M::Padding::Zero, M::Padding::None]
    %w[Day OffsetMinute OffsetSecond Ordinal].each do |name|
      snake = name.gsub(/(?<!^)([A-Z])/, '_\1').downcase
      expected = paddings.map { |padding| B::Component.new(C.const_get(name).new(M.const_get(name).default.with_padding(padding))) }
      assert_equal expected, T.format_description("[#{snake} padding:space][#{snake} padding:zero][#{snake} padding:none]")
    end
    assert_equal [B::Component.new(C::MonthNumerical.new(M::MonthNumerical.default.with_padding(M::Padding::Zero)))],
      T.format_description("[month repr:numerical]")
    assert_equal [B::Component.new(C::WeekNumberIso.new(M::WeekNumberIso.default.with_padding(M::Padding::Zero)))],
      T.format_description("[week_number repr:iso ]")
    assert_equal [B::Component.new(C::WeekdayLong.new(M::WeekdayLong.default))], T.format_description("[weekday repr:long]")
    year = M.const_get(YEAR.name.split("::").last).default.with_padding(M::Padding::Zero).with_sign_is_mandatory(false)
    assert_equal [B::Component.new(YEAR.new(year))], T.format_description("[year repr:full base:calendar]")
    assert_equal [literal("[ ")], T.format_description("[[ ")
    assert_equal [B::Component.new(C::Ignore.new(M::Ignore.count(2)))], T.format_description("[ignore count:2]")
    assert_equal [B::Component.new(C::UnixTimestampNanosecond.new(M::UnixTimestampNanosecond.default.with_sign_is_mandatory(true)))],
      T.format_description("[unix_timestamp precision:nanosecond sign:mandatory]")
    assert_equal [B::Component.new(C::End.new(M::End.default))], T.format_description("[end]")
    assert_equal [B::Component.new(C::End.new(M::End.default.with_trailing_input(M::TrailingInput::Prohibit)))],
      T.format_description("[end trailing_input:prohibit]")
    assert_equal [B::Component.new(C::End.new(M::End.default.with_trailing_input(M::TrailingInput::Discard)))],
      T.format_description("[end trailing_input:discard]")
  end

  # <tt>parsing.rs:1228-1236</tt> and <tt>:1291</tt>: version 3, as time's
  # tests use it.
  def test_format_description_version_3
    v3 = T.format_description("[year]-[month]-[day]", version: 3)
    assert_instance_of FD::FormatDescriptionV3, v3
    assert_equal date(2021, 1, 2), T::Date.parse("2021-01-02", v3)
    assert_equal "2021-01-02", date(2021, 1, 2).format(v3)
    assert_equal date(2021, 1, 2), T::Date.parse("2021-01-02€", T.format_description("[year]-[month]-[day][ignore count:3]", version: 3))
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
  def test_format_description_refuses_what_time_macros_refuses
    {
      ["[foo]", 1] => "invalid component",
      ["[day padding:invalid]", 1] => "invalid modifier value",
      ["[optional[]]", 2] => "missing leading whitespace before nested format description",
      ["[ignore count:0]", 1] => "invalid modifier value",
      ["", 0] => "invalid format description version",
      ["", 4] => "invalid format description version",
      ["", -1] => "expected 1, 2, or 3",
      ["[day]".b, 3] => "byte strings are not permitted",
      ["[optional [[[day]]]", 1] => "internal error: entered unreachable code: internal error: " \
        "closing bracket should have been consumed by `parse_component`",
    }.each do |(text, version), message|
      error = assert_raises(ArgumentError, text) { T.format_description(text, version:) }
      assert_equal message, error.message
    end
  end

  def test_format_description_takes_a_string_and_an_integer
    error = assert_raises(TypeError) { T.format_description(:day) }
    assert_equal "no implicit conversion of Symbol into String", error.message
    error = assert_raises(TypeError) { T.format_description("[day]", version: "2") }
    assert_equal "no implicit conversion of String into Integer", error.message
  end

  # A binary String is a byte string literal, so bytes that are not UTF-8
  # make a Literal, as format_description!(b"\x80") does.
  def test_bytes_that_are_not_utf8_are_a_literal
    bytes = quietly { B::Literal }.new("\x80\x9F".b)
    assert_equal [bytes, B::Component.new(C::Day.new(M::Day.default))], T.format_description("\x80\x9F[day]".b)
  end

  # time-macros 0.2.32 overflows a u8 reading the escapes \xA0 to \xFF
  # (src/helpers/string.rs:154-161), so a byte from 0xA0 is refused with
  # the panic's text, where a build without overflow checks would build
  # other bytes.
  def test_a_byte_from_a0_is_refused_as_time_macros_panics_on_it
    error = assert_raises(ArgumentError) { T.format_description("\xA0".b) }
    assert_equal "attempt to multiply with overflow", error.message
    assert_raises(ArgumentError) { T.format_description("[day]\xFF".b, version: 2) }
  end

  # time-macros has no nesting limit and recurses at every level, so a
  # description nested past time's own limit of 255 is refused before it
  # runs, as the gem refuses a deeper item tree.
  def test_a_description_nested_past_255_is_refused
    nested = -> (depth) { "#{'[optional [' * depth}x#{']]' * depth}" }
    assert_equal 1, T.format_description(nested.call(127), version: 2).size
    [1, 2, 3].each do |version|
      [128, 100_000].each do |depth|
        error = assert_raises(ArgumentError) { T.format_description(nested.call(depth), version:) }
        assert_equal "format items nested more than 255 levels deep", error.message
      end
    end
  end

  # A version 1 or 2 expansion is a &'static slice, which the caller
  # borrows: the Array is frozen, as SliceConversions answers a borrowed
  # Compound's.
  def test_a_version_1_or_2_description_is_a_frozen_array
    items = T.format_description("[day]-[month]", version: 2)
    assert_predicate items, :frozen?
    assert Ractor.shareable?(items)
    assert_equal "02-01", date(2021, 1, 2).format(items)
  end

  # time-macros optimizes the tree it expands (time-macros 0.2.32
  # src/format_description/public/optimizing.rs), so the macro answers
  # fewer items than time's run-time parser for the same text.
  def test_the_expansion_is_optimized_as_time_macros_optimizes_it
    assert_equal [literal("a[b")], T.format_description('a\[b', version: 2)
    assert_equal [literal("a"), literal("["), literal("b")], FD.parse_borrowed(2, 'a\[b')
    assert_equal 'Literal("a[b")', T.format_description('a\[b', version: 3).debug
    assert_equal 'Compound([Literal("a"), Literal("["), Literal("b")])', FD.parse_owned(3, 'a\[b').debug
    assert_equal [B::Optional.new(B::StringLiteral.new("x"))], T.format_description("[optional [x]]", version: 2)
  end

  def test_timestamp_before_1970_answers_as_time_macros_does
    assert_equal "-0.25", T.timestamp("1969-12-31 23:59:59.25").to_s
    assert_equal "-302443199.5", T.timestamp("1960-06-01 12:00:00.5").to_s
    error = assert_raises(ArgumentError) { T.timestamp("1969-12-31 23:59:59") }
    assert_equal "`assume` called with `false`", error.message
  end
end
