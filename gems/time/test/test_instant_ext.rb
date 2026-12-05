# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

using Ferro::Time::Ext::InstantExt

# time's InstantExt on monotonic seconds
# (gems/time/docs/contributors/design.md, "std's Instant").
class TestInstantExt < Minitest::Test
  include TimeSuite

  private def now
    Process.clock_gettime(Process::CLOCK_MONOTONIC, :nanosecond) / 1_000_000_000r
  end

  def test_adding_and_subtracting_moves_by_the_duration
    start = now
    assert_equal start + 5, start.add_signed(Duration.seconds(5))
    assert_equal start - 5, start.add_signed(Duration.seconds(-5))
    assert_equal start - 5, start.sub_signed(Duration.seconds(5))
    assert_equal start + Rational(7, 1_000_000_000), start.checked_add_signed(Duration.nanoseconds(7))
    assert_equal start, start.checked_sub_signed(Duration::ZERO)
    assert_instance_of Rational, start.add_signed(Duration::SECOND)
  end

  # A Float or an Integer reading works as well, its sub-nanosecond part
  # dropped.
  def test_any_numeric_reading_works
    start = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    later = start.add_signed(Duration::SECOND)
    assert_in_delta start + 1, later, 1e-6
    assert_equal 3601, 1.add_signed(Duration::HOUR)
  end

  def test_signed_duration_since
    start = now
    later = start + 2
    assert_equal Duration.seconds(2), later.signed_duration_since(start)
    assert_equal Duration.seconds(-2), start.signed_duration_since(later)
    assert_equal Duration::ZERO, start.signed_duration_since(start)
    assert_raises(TypeError) { start.signed_duration_since("now") }
  end

  # Instant's range ends somewhere on every system: past it the checked
  # methods answer nil and the others raise time's text.
  def test_past_instants_range
    start = now
    assert_nil start.checked_add_signed(Duration::MAX)&.checked_add_signed(Duration::MAX)&.checked_add_signed(Duration::MAX)
    assert_nil start.checked_sub_signed(Duration::MAX)&.checked_sub_signed(Duration::MAX)&.checked_sub_signed(Duration::MAX)
    error = assert_raises(RangeError) { start.add_signed(Duration::MAX).add_signed(Duration::MAX).add_signed(Duration::MAX) }
    assert_equal "overflow when adding duration to instant", error.message
    error = assert_raises(RangeError) { start.sub_signed(Duration::MAX).sub_signed(Duration::MAX).sub_signed(Duration::MAX) }
    assert_equal "overflow when subtracting duration from instant", error.message
  end

  def test_a_reading_that_is_no_instant
    assert_raises(FloatDomainError) { Float::NAN.add_signed(Duration::SECOND) }
    assert_raises(RangeError) { (10 ** 40).add_signed(Duration::SECOND) }
    assert_raises(TypeError) { now.add_signed(5) }
  end
end
