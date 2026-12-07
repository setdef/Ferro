# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

using Ferro::Time::SystemTimeArithmetic

# time's impls with SystemTime on the left, under the refinement that
# binds them on Ruby's ::Time.
class TestSystemTimeArithmetic < Minitest::Test
  include TimeSuite

  EPOCH = ::Time.at(0).utc

  def test_adding_and_subtracting_a_duration
    assert_equal ::Time.utc(1970, 1, 1, 1), EPOCH + Duration::HOUR
    assert_equal ::Time.utc(1969, 12, 31, 23), EPOCH - Duration::HOUR
    assert_equal ::Time.utc(1969, 12, 31, 23), EPOCH + -Duration::HOUR
    assert_equal ::Time.at(1, 500, :nsec, in: "UTC"), EPOCH + Duration.new(1, 500)
    assert_equal EPOCH, EPOCH + Duration::ZERO
    assert_predicate EPOCH.localtime + Duration::SECOND, :utc?
  end

  def test_assigning_operators_take_a_duration
    time = EPOCH
    time += Duration::MINUTE
    time -= Duration::SECOND
    assert_equal ::Time.at(59).utc, time
  end

  # Past SystemTime's range std panics; the refinement raises its text.
  def test_a_result_past_system_times_range_raises_stds_text
    error = assert_raises(RangeError) { EPOCH + Duration::MAX + Duration::MAX }
    assert_match(/overflow when (adding duration to|subtracting duration from) `SystemTime`/, error.message)
    error = assert_raises(RangeError) { EPOCH - Duration::MAX - Duration::MAX }
    assert_match(/overflow when subtracting duration from `SystemTime`/, error.message)
  end

  def test_subtracting_a_time_value_gives_the_span_since_it
    time = ::Time.utc(2026, 1, 2, 3, 4, 5)
    utc = T::UtcDateTime.from(::Time.utc(2026, 1, 1))
    assert_equal Duration.hours(27) + Duration.minutes(4) + Duration.seconds(5), time - utc
    assert_equal time - utc, time - utc.to_offset(T::UtcOffset.from_hms(5, 0, 0))
    assert_equal time - utc, time - T::Timestamp.from(utc)
    assert_equal(-(utc - time), time - utc)
    assert_equal(-(T::Timestamp.from(utc) - time), time - T::Timestamp.from(utc))
  end

  # A Windows SystemTime ends in the year 30828 and starts in 1601, so a
  # result past either end is std's panic there; a Unix SystemTime holds it.
  def test_a_result_past_either_end_of_a_windows_system_time
    last = ::Time.at(WINDOWS_LAST_SECOND, 477_580_700, :nsec).utc
    step = Duration.new(0, 100)
    assert_equal ::Time.at(WINDOWS_LAST_SECOND, 477_580_600, :nsec).utc, last - step
    first = ::Time.at(-11_644_473_600).utc
    assert_equal ::Time.at(-11_644_473_599).utc, first + Duration::SECOND
    if Gem.win_platform?
      error = assert_raises(RangeError) { last + step }
      assert_equal "overflow when adding duration to `SystemTime`", error.message
      error = assert_raises(RangeError) { first - Duration::SECOND }
      assert_equal "overflow when subtracting duration from `SystemTime`", error.message
    else
      assert_equal ::Time.at(WINDOWS_LAST_SECOND, 477_580_800, :nsec).utc, last + step
      assert_equal ::Time.at(-11_644_473_601).utc, first - Duration::SECOND
    end
  end

  # A ::Time 12 million years on: a Unix SystemTime holds it and time's
  # From<SystemTime> panics on it; Windows' SystemTime, which ends in the
  # year 30828, cannot hold it, so std refuses it first.
  def test_a_time_time_cannot_convert_raises_the_panics_text
    far = ::Time.at(400_000_000_000_000)
    expected = Gem.win_platform? ? "overflow when adding duration to `SystemTime`" : "overflow adding duration to date"
    [T::UtcDateTime::UNIX_EPOCH, T::OffsetDateTime::UNIX_EPOCH].each do |value|
      error = assert_raises(RangeError) { far - value }
      assert_equal expected, error.message
    end
  end

  # Anything else is Ruby's own Time arithmetic.
  def test_everything_else_is_rubys
    assert_equal ::Time.at(1).utc, EPOCH + 1
    assert_equal ::Time.at(-1).utc, EPOCH - 1
    assert_in_delta 1.0, ::Time.at(1) - ::Time.at(0)
    assert_raises(TypeError) { EPOCH + T::Date::MIN }
    assert_raises(TypeError) { EPOCH - T::Date::MIN }
  end

  # Comparison asks the gem's value through Ruby's own Time#<=>.
  def test_comparison_needs_no_refinement
    utc = T::UtcDateTime::UNIX_EPOCH
    assert_equal EPOCH, utc.to_time
    assert EPOCH == utc
    assert_operator EPOCH, :<, utc + Duration::SECOND
  end
end
