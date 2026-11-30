# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# arboard's Debug texts, as debug answers them, and inspect, which stays
# Ruby's (doc/contributors/design/translation.md). Rust formats each
# text, so these strings are what format!("{:?}") gives for arboard
# 3.7.0; the Rust tests in ext/ferro_arboard/src pin the same strings
# against the crate.
class TestDebug < Minitest::Test
  include ClipboardSuite

  RED_THEN_GREEN = [255, 0, 0, 255, 0, 255, 0, 255].pack("C*")

  # arboard's hand-written Debug for Error: the variant, then the Display
  # text in quotes (src/common.rs:69-90).
  def test_each_error_variant_debugs_as_arboard_does
    {
      ContentNotAvailable: NOT_AVAILABLE,
      ClipboardNotSupported: NOT_SUPPORTED,
      ClipboardOccupied: OCCUPIED,
      ConversionFailure: CONVERSION_FAILURE,
    }.each do |name, message|
      error = Ferro::Arboard::Error.const_get(name).new

      assert_equal %(#{name} - "#{message}"), error.debug
    end
  end

  def test_a_variant_debugs_as_its_variant_whatever_its_message
    error = Ferro::Arboard::Error::ClipboardOccupied.new("custom")

    assert_equal %(ClipboardOccupied - "#{OCCUPIED}"), error.debug
  end

  # Unknown's name is the pattern arboard stringifies, Unknown { .. }
  # (src/common.rs:82-87).
  def test_unknown_debugs_with_its_description
    error = Ferro::Arboard::Error::Unknown.new("pasteboard unavailable")

    assert_equal 'Unknown { .. } - "Unknown error while interacting with the clipboard: pasteboard unavailable"',
      error.debug
  end

  # ImageData derives Debug (src/common.rs:126); its Cow<[u8]> prints as a
  # list of bytes.
  def test_image_data_debugs_as_its_derived_debug
    image = Ferro::Arboard::ImageData.new(width: 2, height: 1, bytes: RED_THEN_GREEN)

    assert_equal "ImageData { width: 2, height: 1, bytes: [255, 0, 0, 255, 0, 255, 0, 255] }", image.debug
    assert_equal "ImageData { width: 0, height: 0, bytes: [] }",
      Ferro::Arboard::ImageData.new(width: 0, height: 0, bytes: "").debug
  end

  def test_image_data_debug_takes_what_arboards_fields_hold
    assert_raises(RangeError) { Ferro::Arboard::ImageData.new(width: -1, height: 1, bytes: "").debug }
    assert_raises(TypeError) { Ferro::Arboard::ImageData.new(width: 1, height: 1, bytes: nil).debug }
  end

  # A Rust caller cannot give arboard's usize fields a fraction, so a Float,
  # or anything that only converts to an Integer, raises at the call.
  def test_image_data_debug_refuses_a_dimension_that_is_not_an_integer
    convertible = Object.new
    def convertible.to_int = 1

    [1.0, 1.9, Rational(1), "1", nil, convertible].each do |value|
      [{ width: value, height: 1 }, { width: 1, height: value }].each do |dimensions|
        error = assert_raises(TypeError) { Ferro::Arboard::ImageData.new(bytes: "abcd", **dimensions).debug }

        assert_equal "no implicit conversion of #{value.class} into Integer", error.message
      end
    end
  end

  def test_inspect_stays_rubys
    image = Ferro::Arboard::ImageData.new(width: 2, height: 1, bytes: RED_THEN_GREEN)
    error = Ferro::Arboard::Error::ConversionFailure.new

    assert_equal "#<data Ferro::Arboard::ImageData width=2, height=1, bytes=#{RED_THEN_GREEN.inspect}>", image.inspect
    assert_equal "#<Ferro::Arboard::Error::ConversionFailure: #{CONVERSION_FAILURE}>", error.inspect
  end

  def test_the_native_layer_is_private
    refute_includes Ferro::Arboard.constants, :Native
    assert_raises(NameError) { Ferro::Arboard::Native }
  end
end
