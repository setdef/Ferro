# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# ImageData, a value with arboard's fields. desktop/test_image_data.rb sends
# images through a real clipboard, and the shapes ferro-arboard refuses before
# arboard sees them (doc/contributors/design/gems/arboard.md, "The image
# guard").
class TestImageData < Minitest::Test
  include ClipboardSuite

  RED_THEN_GREEN = [255, 0, 0, 255, 0, 255, 0, 255].pack("C*").freeze

  def test_it_is_a_value_with_arboards_fields
    by_keyword = Ferro::Arboard::ImageData.new(width: 2, height: 1, bytes: RED_THEN_GREEN)
    by_position = Ferro::Arboard::ImageData.new(2, 1, RED_THEN_GREEN)

    assert_equal by_keyword.to_h, by_position.to_h
    assert_equal [2, 1, RED_THEN_GREEN], [by_keyword.width, by_keyword.height, by_keyword.bytes]
    assert_predicate by_keyword, :frozen?
  end

  # arboard derives only Debug and Clone for ImageData (src/common.rs:126),
  # so Rust code cannot compare two, and neither can Ruby code: `==`, `eql?`,
  # and `hash` are Ruby's identity, where Data's would compare the fields.
  def test_it_compares_by_identity
    image = Ferro::Arboard::ImageData.new(width: 2, height: 1, bytes: RED_THEN_GREEN)

    [
      Ferro::Arboard::ImageData.new(width: 2, height: 1, bytes: RED_THEN_GREEN),
      image.dup,
      image.clone,
      image.with(width: 2),
].each do |other|
      refute_equal image, other
      refute image.eql?(other)
      refute_equal image.hash, other.hash
      assert_equal image.to_h, other.to_h
    end
    assert_equal image, image
    assert image.eql?(image)
    assert_equal image.hash, image.hash
  end

  def test_to_owned_img_answers_the_image_itself
    image = Ferro::Arboard::ImageData.new(width: 2, height: 1, bytes: RED_THEN_GREEN)

    assert_same image, image.to_owned_img
  end

  # arboard's Clone and to_owned_img give an image bytes of its own
  # (src/common.rs:126, :141-149), so nothing done through a copy reaches
  # the original. A Ruby image holds its bytes frozen, so a copy that
  # shares them can change nothing, and the image is shareable.
  def test_an_image_holds_its_bytes_frozen
    pixels = RED_THEN_GREEN.dup
    image = Ferro::Arboard::ImageData.new(width: 2, height: 1, bytes: pixels)

    assert_predicate image.bytes, :frozen?
    assert Ractor.shareable?(image), "an image with Integer sizes is shareable"
    refute_predicate pixels, :frozen?, "the caller's String is left as it was"
    pixels << "\x00\x00\x00\xFF".b
    assert_equal RED_THEN_GREEN, image.bytes, "a change to the caller's String reached the image"
  end

  # Bytes cross as binary Strings, as the translation table's bytes row has
  # it, so an image holds its bytes in binary whatever encoding they came
  # in, and a frozen String in another encoding is copied.
  def test_an_image_holds_its_bytes_in_binary
    [RED_THEN_GREEN.dup.force_encoding(Encoding::UTF_8), RED_THEN_GREEN.dup.force_encoding(Encoding::UTF_8).freeze].each do |pixels|
      image = Ferro::Arboard::ImageData.new(width: 2, height: 1, bytes: pixels)

      assert_equal Encoding::BINARY, image.bytes.encoding
      assert_predicate image.bytes, :frozen?
      assert_equal RED_THEN_GREEN, image.bytes
      assert_equal Encoding::UTF_8, pixels.encoding, "the caller's String is left as it was"
      assert_equal Encoding::BINARY, image.with(bytes: pixels).bytes.encoding
    end
  end

  def test_a_frozen_string_is_kept_as_it_is
    image = Ferro::Arboard::ImageData.new(width: 2, height: 1, bytes: RED_THEN_GREEN)

    assert_same RED_THEN_GREEN, image.bytes
  end

  def test_no_copy_can_change_the_original
    image = Ferro::Arboard::ImageData.new(width: 2, height: 1, bytes: RED_THEN_GREEN.dup)

    {
      "dup" => image.dup,
      "clone" => image.clone,
      "with" => image.with(width: 1),
      "with new bytes" => image.with(bytes: RED_THEN_GREEN.dup),
      "to_owned_img" => image.to_owned_img,
      "Marshal" => Marshal.load(Marshal.dump(image)),
    }.each do |how, copy|
      assert_raises(FrozenError, how) { copy.bytes << "\x00".b }
      assert Ractor.shareable?(copy), "a copy by #{how} is shareable"
    end
    assert_equal RED_THEN_GREEN, image.bytes
  end

  # Rust's into_owned_bytes moves the bytes out to the caller, who owns
  # them (src/common.rs:135-139): here a String of the caller's own, not
  # frozen, which the image does not share.
  def test_into_owned_bytes_answers_a_copy_the_caller_owns
    image = Ferro::Arboard::ImageData.new(width: 2, height: 1, bytes: RED_THEN_GREEN)

    owned = image.into_owned_bytes
    owned << "\x00".b

    refute_predicate owned, :frozen?
    assert_equal RED_THEN_GREEN, image.bytes
  end

  def test_into_owned_bytes_does_not_consume_the_image
    image = Ferro::Arboard::ImageData.new(width: 2, height: 1, bytes: RED_THEN_GREEN)
    image.into_owned_bytes

    assert_equal RED_THEN_GREEN, image.into_owned_bytes
    assert_equal RED_THEN_GREEN, image.bytes
  end
end
