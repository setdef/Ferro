# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"
require "date"

# Ruby's ::Time stands for Rust's SystemTime, and OffsetDateTime and
# UtcDateTime convert to and from it and compare with it through time's
# own impls. Ferro::Time is not ::Time, and code in the
# Ferro namespace names Ruby's with ::Time.
class TestSystemTime < Minitest::Test
  include TimeSuite

  # What a SystemTime keeps of +nanoseconds+: all of them on Unix, and
  # whole 100 ns intervals on Windows, which counts in them from 1601
  # (std's sys/pal/windows/time.rs).
  private def kept(nanoseconds)
    Gem.win_platform? ? nanoseconds - (nanoseconds % 100) : nanoseconds
  end

  def test_from_reads_the_instant_in_utc
    ruby = ::Time.at(1_546_345_845, 123_456_789, :nsec, in: "-05:00")
    [T::OffsetDateTime, T::UtcDateTime].each do |klass|
      value = klass.from(ruby)
      assert_equal 1_546_345_845_000_000_000 + kept(123_456_789), value.unix_timestamp_nanos, klass.name
      assert_equal 12, value.hour, klass.name
    end
    assert_predicate T::OffsetDateTime.from(ruby).offset, :is_utc
  end

  def test_to_time_is_a_utc_ruby_time_at_the_same_instant
    value = datetime(2019, 1, 1, 12, 30, 45, 123_456_700).assume_offset(offset(-5))
    ruby = value.to_time
    assert_instance_of ::Time, ruby
    assert_predicate ruby, :utc?
    assert_equal [1_546_363_845, 123_456_700], [ruby.to_i, ruby.nsec]
    assert_equal value, T::OffsetDateTime.from(ruby)
    assert_equal value.to_utc, T::UtcDateTime.from(value.to_utc.to_time)
  end

  # A SystemTime keeps a nanosecond on Unix and 100 ns on Windows; the
  # instant written back is what it kept.
  def test_a_system_time_keeps_its_platform_s_precision
    value = datetime(2019, 1, 1, 12, 30, 45, 123_456_789).as_utc
    assert_equal kept(123_456_789), value.to_time.nsec
    assert_equal kept(123_456_789), T::UtcDateTime.from(::Time.at(0, 123_456_789, :nsec)).nanosecond
  end

  def test_instants_before_the_epoch_round_trip
    # 1601-01-01, the earliest a Windows SystemTime holds, and later.
    [-1, -86_401, -11_644_473_600].each do |seconds|
      [0, 100, 999_999_900].each do |nanoseconds|
        ruby = ::Time.at(seconds, nanoseconds, :nsec, in: "UTC")
        value = T::OffsetDateTime.from(ruby)
        assert_equal (seconds * 1_000_000_000) + nanoseconds, value.unix_timestamp_nanos
        assert_equal ruby, value.to_time
      end
    end
  end

  # A Ruby Time can hold a finer fraction than a SystemTime; it is dropped,
  # as a SystemTime cannot hold it.
  def test_a_fraction_finer_than_a_nanosecond_is_dropped
    ruby = ::Time.at(Rational(1, 3))
    assert_equal kept(333_333_333), T::OffsetDateTime.from(ruby).nanosecond
  end

  # Year 1 is a SystemTime on Unix and not on Windows, where std refuses to
  # build one before 1601, with its own panic message.
  def test_an_instant_before_1601_is_a_system_time_only_on_unix
    year_one = T::OffsetDateTime.from_unix_timestamp(-62_135_596_800)
    if Gem.win_platform?
      error = assert_raises(RangeError) { T::OffsetDateTime.from(::Time.at(-62_135_596_800)) }
      assert_equal "overflow when subtracting duration from `SystemTime`", error.message
      error = assert_raises(RangeError) { year_one.to_time }
      assert_equal "overflow when subtracting duration from `SystemTime`", error.message
    else
      assert_equal year_one, T::OffsetDateTime.from(::Time.at(-62_135_596_800))
      assert_equal(-62_135_596_800, year_one.to_time.to_i)
    end
  end

  def test_the_comparisons_take_a_ruby_time_on_the_right
    value = T::OffsetDateTime.from_unix_timestamp(100)
    assert_equal value, ::Time.at(100)
    refute_equal value, ::Time.at(101)
    assert_equal(-1, value <=> ::Time.at(101))
    assert_operator value, :<, ::Time.at(101)
    assert_equal Duration.seconds(-1), value - ::Time.at(101)
    utc = T::UtcDateTime.from_unix_timestamp(100)
    assert_equal utc, ::Time.at(100)
    assert_equal Duration::SECOND, utc - ::Time.at(99)
    # Ruby's own ::Time#<=> asks the other value when it is not a Time
    # (time.c:3987 at v4.0.9), so the comparisons work from Ruby's side too,
    # as time's impls with SystemTime on the left do; Time#- does not.
    assert_equal ::Time.at(100), value
    assert_operator ::Time.at(99), :<, value
    assert_raises(TypeError) { ::Time.at(100) - value }
  end

  def test_offset_and_utc_date_times_convert_and_compare_with_each_other
    odt = datetime(2019, 1, 1, 13).assume_offset(offset(1))
    utc = datetime(2019, 1, 1, 12).as_utc
    assert_equal utc, odt
    assert_equal odt, utc
    assert_equal utc, T::UtcDateTime.from(odt)
    assert_equal odt, T::OffsetDateTime.from(utc)
    assert_equal Duration.hours(1), (odt + Duration.hours(1)) - utc
    assert_equal Duration.hours(-1), utc - (odt + Duration.hours(1))
    assert_equal 0, utc <=> odt
  end

  # time's From<SystemTime> panics past its range; the gem refuses first
  # with time's message. About 12,700 years from 1970 passes year 9999,
  # and about 1,270,000 years passes year 999,999 of large-dates. A Windows
  # SystemTime ends in the year 30828, so with large-dates std refuses
  # that ::Time before time could.
  def test_a_ruby_time_past_time_s_years_raises_range_error
    seconds = LARGE_DATES ? 40_000_000_000_000 : 400_000_000_000
    error = assert_raises(RangeError) { T::OffsetDateTime.from(::Time.at(seconds)) }
    expected = SYSTEM_TIME_ENDS_FIRST ? "overflow when adding duration to `SystemTime`" : "overflow adding duration to date"
    assert_equal expected, error.message
    error = assert_raises(RangeError) { T::UtcDateTime.from(::Time.at(-seconds)) }
    # Before 1601 std refuses first on Windows (see above).
    expected = Gem.win_platform? ? "overflow when subtracting duration from `SystemTime`" : "overflow subtracting duration from date"
    assert_equal expected, error.message
    assert_raises(RangeError) { T::OffsetDateTime::UNIX_EPOCH == ::Time.at(seconds) }
    assert_raises(TypeError) { T::OffsetDateTime.from(1_546_345_845) }
  end

  # A Windows SystemTime ends 477,580,700 ns into second 910,692,730,085
  # after the epoch, in the year 30828, which is past the year 9999. A
  # ::Time at that instant is a SystemTime on every system: with large-dates
  # it converts, and without it time refuses it with its own message. A
  # ::Time a step past it is a SystemTime on Unix, which converts or meets
  # time's own range the same way, and on Windows std refuses it with its
  # message before time sees it.
  def test_a_ruby_time_at_the_end_of_a_windows_system_time_and_a_step_past_it
    last = ::Time.at(WINDOWS_LAST_SECOND, 477_580_700, :nsec)
    past = ::Time.at(WINDOWS_LAST_SECOND, 477_580_800, :nsec)
    {
      T::OffsetDateTime => "overflow adding duration to date",
      T::UtcDateTime => "overflow adding duration to date",
      T::Timestamp => "SystemTime value is out of valid range: ComponentRange { name: \"seconds\", is_conditional: false }",
    }.each do |klass, range_text|
      if LARGE_DATES
        assert_equal last, klass.from(last).to_time, klass.name
      else
        assert_equal range_text, assert_raises(RangeError, klass.name) { klass.from(last) }.message, klass.name
      end
      if Gem.win_platform?
        error = assert_raises(RangeError, klass.name) { klass.from(past) }
        assert_equal "overflow when adding duration to `SystemTime`", error.message, klass.name
      elsif LARGE_DATES
        assert_equal past, klass.from(past).to_time, klass.name
      else
        assert_equal range_text, assert_raises(RangeError, klass.name) { klass.from(past) }.message, klass.name
      end
    end
  end

  # Rust has no SystemTime to compare with or subtract where Windows holds
  # none, so a comparison or a span with a ::Time outside what a Windows
  # SystemTime holds is refused as a conversion is, before the epoch of
  # 1601 and after the year 30828. A Unix SystemTime holds the earlier one.
  def test_a_ruby_time_outside_a_windows_system_time_is_refused_in_comparisons_and_spans
    past = ::Time.at(WINDOWS_LAST_SECOND + 1)
    before = ::Time.at(-11_644_473_601)
    [T::OffsetDateTime::UNIX_EPOCH, T::UtcDateTime::UNIX_EPOCH, T::Timestamp::UNIX_EPOCH].each do |value|
      if Gem.win_platform?
        [[past, "overflow when adding duration to `SystemTime`"], [before, "overflow when subtracting duration from `SystemTime`"]].each do |time, text|
          %i[== <=> -].each do |operator|
            error = assert_raises(RangeError, "#{value.class.name} #{operator}") { value.public_send(operator, time) }
            assert_equal text, error.message, "#{value.class.name} #{operator}"
          end
        end
      else
        assert_operator value, :>, before, value.class.name
        assert_equal Duration.seconds(11_644_473_601), value - before, value.class.name
      end
    end
  end

  # The last date a build holds as a ::Time: a SystemTime holds it on Unix,
  # and std refuses it on Windows with large-dates, since the year 999,999
  # is past the year 30828, with the message std panics with.
  def test_the_last_date_converts_to_a_ruby_time_where_a_system_time_holds_it
    last = T::UtcDateTime::MAX
    [last, T::OffsetDateTime.from(last), T::Timestamp.from(last)].each do |value|
      if SYSTEM_TIME_ENDS_FIRST
        error = assert_raises(RangeError, value.class.name) { value.to_time }
        assert_equal "overflow when adding duration to `SystemTime`", error.message, value.class.name
      else
        assert_equal last.unix_timestamp, value.to_time.to_i, value.class.name
        assert_equal last.year, value.to_time.year, value.class.name
      end
    end
  end

  # Inside module Ferro a bare Time names Ferro::Time once ferro-time is
  # loaded (see the README), so the gems write ::Time for Ruby's.
  def test_a_bare_time_inside_ferro_names_this_module
    assert_same Ferro::Time, Ferro.module_eval("Time")
    assert_same ::Time, Ferro.module_eval("::Time")
    refute_same ::Time, Ferro::Time::Time
    refute_same ::Date, Ferro::Time::Date
  end
end
