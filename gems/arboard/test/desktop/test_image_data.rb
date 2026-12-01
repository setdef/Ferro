# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# ImageData, and the shapes ferro-arboard refuses before arboard sees them
# (doc/contributors/design/gems/arboard.md, "The image guard").
class TestClipboardImageData < Minitest::Test
  include ClipboardSuite

  RED_THEN_GREEN = [255, 0, 0, 255, 0, 255, 0, 255].pack("C*")

  def test_a_drawable_image_reaches_the_clipboard
    clipboard.set_image(Ferro::Arboard::ImageData.new(width: 2, height: 1, bytes: RED_THEN_GREEN))

    read = clipboard.get_image
    assert_equal RED_THEN_GREEN, read.bytes
    assert Ractor.shareable?(read), "an image read from the clipboard holds its bytes frozen"
  end

  # Each shape raises ConversionFailure, or is drawn, as this platform's
  # arboard decides. On Linux and Windows the PNG encoder arboard calls
  # asserts the byte count (image 0.25.10 src/codecs/png.rs:740-746), so
  # ferro-arboard refuses every shape whose bytes are not four a pixel
  # before arboard sees it. An empty image of zero size reaches arboard,
  # which raises ConversionFailure itself: on Linux before it writes
  # anything (src/platform/linux/mod.rs:33-35), on Windows once it has
  # emptied the clipboard (src/platform/windows.rs:712-721), when the
  # encoder refuses a zero width. On macOS ferro-arboard refuses only the
  # empty buffer, which arboard would panic on (src/platform/osx.rs:58-69),
  # and arboard itself refuses the rest, when CGImageCreate fails
  # (osx.rs:80-95); the two shapes DRAWN_ON lists it draws, from the first
  # width * height * 4 bytes, since it builds the image with 4 * width bytes
  # a row from however many bytes it gets (osx.rs:80-95). The platform is a
  # value, so every system runs every shape. A refused shape leaves the
  # clipboard its text, which shows no image reached it: arboard clears the
  # clipboard only after it converts the image (osx.rs:345-347), except
  # where EMPTIED_ON says it empties the clipboard first.
  DRAWN_ON = {
    "too many bytes" => %i[macos],
    "a byte count that is not a pixel" => %i[macos],
  }.freeze

  EMPTIED_ON = {
    "zero size" => %i[windows],
  }.freeze

  {
    "zero width" => [0, 1, "\x00" * 4],
    "zero height" => [1, 0, "\x00" * 4],
    "zero size" => [0, 0, ""],
    "no bytes" => [1, 1, ""],
    "too few bytes" => [2, 1, "\x00" * 4],
    "too many bytes" => [2, 1, RED_THEN_GREEN + ("\x00" * 4).b],
    "a byte count that is not a pixel" => [1, 1, "\x01\x02\x03\xFF\x05"],
  }.each do |shape, (width, height, bytes)|
    define_method("test_#{shape.tr(' ', '_')}_is_refused_or_drawn_as_this_platform_does") do
      clipboard.set_text("keep me")
      image = Ferro::Arboard::ImageData.new(width:, height:, bytes: bytes.b)

      if DRAWN_ON.fetch(shape, []).include?(PLATFORM)
        clipboard.set_image(image)

        drawn = clipboard.get_image
        assert_equal [width, height, bytes.b.byteslice(0, width * height * 4)], [drawn.width, drawn.height, drawn.bytes]
      else
        error = assert_raises(Ferro::Arboard::Error::ConversionFailure) { clipboard.set_image(image) }

        assert_equal CONVERSION_FAILURE, error.message
        if EMPTIED_ON.fetch(shape, []).include?(PLATFORM)
          assert_no_text
        else
          assert_equal "keep me", clipboard.get_text
        end
      end
    end
  end

  def test_a_huge_width_that_overflows_raises_conversion_failure
    image = Ferro::Arboard::ImageData.new(width: 2 ** 63, height: 4, bytes: "\x00" * 4)

    assert_raises(Ferro::Arboard::Error::ConversionFailure) { clipboard.set_image(image) }
  end

  def test_dimensions_outside_usize_raise_range_error
    assert_raises(RangeError) { clipboard.set_image(Ferro::Arboard::ImageData.new(width: -1, height: 1, bytes: "abcd")) }
    assert_raises(RangeError) { clipboard.set_image(Ferro::Arboard::ImageData.new(width: 2 ** 70, height: 1, bytes: "abcd")) }
  end

  # A Rust caller cannot give arboard's usize fields a fraction, so a Float,
  # or anything that only converts to an Integer, raises, and no image
  # reaches the clipboard.
  def test_a_dimension_that_is_not_an_integer_raises_type_error
    convertible = Object.new
    def convertible.to_int = 1

    [1.0, 1.9, Rational(1), "1", nil, convertible].each do |value|
      [{ width: value, height: 1 }, { width: 1, height: value }].each do |dimensions|
        clipboard.set_text("keep me")
        image = Ferro::Arboard::ImageData.new(bytes: "abcd", **dimensions)

        error = assert_raises(TypeError) { clipboard.set_image(image) }

        assert_equal "no implicit conversion of #{value.class} into Integer", error.message
        assert_equal "keep me", clipboard.get_text
      end
    end
  end

  def test_set_image_takes_only_image_data
    error = assert_raises(TypeError) { clipboard.set_image([1, 1, "abcd"]) }

    assert_equal "wrong argument type Array (expected Ferro::Arboard::ImageData)", error.message
  end
end
