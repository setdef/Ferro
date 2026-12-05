# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# time's extension traits are refinements, so a file that does not bring
# one in with +using+ sees Ruby's Integer, Float, and ::Time unchanged,
# even with the gem loaded and other files using them
# (docs/contributors/design/translation.md).
class TestExtScope < Minitest::Test
  def test_ruby_s_classes_are_unchanged_without_using
    assert_raises(NoMethodError) { 5.seconds }
    assert_raises(NoMethodError) { 1.5.weeks }
    assert_raises(NoMethodError) { 5.std_seconds }
    assert_raises(NoMethodError) { ::Time.now.signed_duration_since(::Time.now) }
    refute_respond_to 5, :seconds
    refute_respond_to ::Time.now, :checked_add_signed
    refute_respond_to 1.5, :add_signed
  end

  # SliceConversions and SliceEquality too: without them, Array has no try_from and its ==
  # is Ruby's.
  def test_rubys_array_is_unchanged_without_using
    literal = Ferro::Time::FormatDescription::BorrowedFormatItem::StringLiteral.new("")
    compound = Ferro::Time::FormatDescription::BorrowedFormatItem::Compound.new([literal])
    refute_respond_to Array, :try_from
    refute [literal] == compound
  end

  # IoErrorConversion too: without it, Ruby's I/O errors have no try_from.
  def test_rubys_io_errors_are_unchanged_without_using
    refute_respond_to IOError, :try_from
    refute_respond_to SystemCallError, :try_from
  end

  # SystemTimeArithmetic too: without it, ::Time#+ is Ruby's, which takes
  # no SignedDuration.
  def test_ruby_s_time_arithmetic_is_unchanged_without_using
    error = assert_raises(TypeError) { ::Time.at(0) + Ferro::Time::Duration::SECOND }
    assert_equal "can't convert Ferro::Time::SignedDuration into an exact number", error.message
    assert_raises(TypeError) { ::Time.at(0) - Ferro::Time::UtcDateTime::UNIX_EPOCH }
  end
end
