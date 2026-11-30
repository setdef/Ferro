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

  RED_THEN_GREEN = [255, 0, 0, 255, 0, 255, 0, 255].pack("C*")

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

  def test_into_owned_bytes_answers_the_bytes
    image = Ferro::Arboard::ImageData.new(width: 2, height: 1, bytes: RED_THEN_GREEN)

    assert_same image.bytes, image.into_owned_bytes
  end

  def test_into_owned_bytes_does_not_consume_the_image
    image = Ferro::Arboard::ImageData.new(width: 2, height: 1, bytes: RED_THEN_GREEN)
    image.into_owned_bytes

    assert_equal RED_THEN_GREEN, image.into_owned_bytes
    assert_equal RED_THEN_GREEN, image.bytes
  end
end
