# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"
require "tmpdir"
require "zlib"

# Hints and images are Linux's, so the file runs there and nowhere else.
return unless NotifySuite::PLATFORM == :linux

# The Linux halves of notify-rust's builder: hints, and images from pixels
# and files, read back through notify-rust's own fields and Debug text.
class TestNotificationLinux < Minitest::Test
  include NotifySuite

  NotifyRust = Ferro::NotifyRust

  private def notification
    NotifyRust::Notification.new
  end

  def test_linux_hints_are_a_set_and_custom_hints_keep_one_per_name
    hint = NotifyRust::Hint
    built = notification.hint(hint::Resident.new(true)).hint(hint::Resident.new(true))
      .hint(hint::Custom.new("foo", "bar1")).hint(hint::Custom.new("foo", "bar2")).urgency(urgency::Critical)

    assert_equal Set[hint::Resident.new(true), hint::Urgency.new(urgency::Critical)], built.hints
    assert_includes built.debug, %(("foo", String): Custom("foo", "bar2"))
    refute_includes built.debug, "bar1"
    assert_raises(TypeError) { built.hint("resident") }
  end

  def test_linux_hints_are_a_frozen_set_of_frozen_hints
    built = notification.hint(NotifyRust::Hint::Resident.new(true))

    assert_predicate built.hints, :frozen?
    assert_raises(FrozenError) { built.hints << NotifyRust::Hint::Transient.new(true) }
    assert_equal Set[NotifyRust::Hint::Resident.new(true)], built.hints
  end

  def test_linux_hints_can_be_assigned
    built = notification.hint(NotifyRust::Hint::Resident.new(true))
    built.hints = [NotifyRust::Hint::Transient.new(true)]

    assert_equal Set[NotifyRust::Hint::Transient.new(true)], built.hints
  end

  # A one-pixel PNG, written with Zlib, for Image.open.
  private def png(path, pixel)
    chunk = lambda do |type, data|
      [data.bytesize].pack("N") + type + data + [Zlib.crc32(type + data)].pack("N")
    end
    File.binwrite(path, "\x89PNG\r\n\x1a\n".b + chunk.call("IHDR", [1, 1, 8, 2, 0, 0, 0].pack("NNCCCCC")) +
      chunk.call("IDAT", Zlib::Deflate.deflate("\0#{pixel}".b)) + chunk.call("IEND", ""))
  end

  def test_linux_images_from_pixels_and_files
    Dir.mktmpdir do |dir|
      path = File.join(dir, "red.png")
      png(path, "\xFF\x00\x00".b)
      image = NotifyRust::Image.open(path)

      assert_equal NotifyRust::Image.from_rgb(1, 1, "\xFF\x00\x00".b), image
      assert_equal image.hash, NotifyRust::Image.from_rgb(1, 1, "\xFF\x00\x00".b).hash
      assert_predicate image, :frozen?
      assert_equal "Image { width: 1, height: 1, rowstride: 3, alpha: false, bits_per_sample: 8, channels: 3, " \
        "data: [255, 0, 0] }", image.debug
      assert_match(/\A#<Ferro::NotifyRust::Image:0x\h+>\z/, image.inspect)
      hinted = notification.image(path).hints.first

      assert_equal NotifyRust::Hint::ImageData.new(image), hinted
      assert_predicate hinted.to_a.first, :frozen?
      assert_equal "ImageData(#{image.debug})", hinted.debug
      assert_includes notification.image_data(image).hints, NotifyRust::Hint::ImageData.new(image)
    end
  end

  # Image derives Clone (src/image.rs:20), so dup and clone answer an equal
  # copy, frozen as every Image is.
  def test_linux_an_image_copies_as_the_crate_clones_it
    image = NotifyRust::Image.from_rgb(1, 1, "\xFF\x00\x00".b)

    [image.dup, image.clone, image.clone(freeze: true), image.clone(freeze: false)].each do |copy|
      assert_instance_of NotifyRust::Image, copy
      refute_same image, copy
      assert_equal image, copy
      assert_equal image.hash, copy.hash
      assert_equal image.debug, copy.debug
      assert_predicate copy, :frozen?
    end
    assert_raises(ArgumentError) { image.clone(freeze: 1) }
  end

  # Image::from_raw_data multiplies i32s (src/image.rs:40-47), which wraps
  # in a release build, the profile the compile tasks and an installed gem
  # use: 65536 * 65536 is 2**32, which an i32 holds as 0, so an empty String
  # is the size the crate wants.
  def test_linux_a_size_whose_product_overflows_wraps_as_a_release_build_does
    image = NotifyRust::Image.from_rgb(65_536, 65_536, "")

    assert_equal "Image { width: 65536, height: 65536, rowstride: 196608, alpha: false, bits_per_sample: 8, " \
      "channels: 3, data: [] }", image.debug
    assert_raises(NotifyRust::ImageError::WrongDataSize) { NotifyRust::Image.from_rgb(65_536, 65_536, "\0") }
  end

  # Each ImageError keeps the Debug text of the error notify-rust returned
  # (src/image.rs:127); one Ruby code made is rebuilt where the variant
  # holds nothing, and CantOpen, which holds the image crate's error, has
  # none.
  def test_linux_image_errors_are_notify_rusts
    image = NotifyRust::Image
    wrong = assert_raises(NotifyRust::ImageError::WrongDataSize) { image.from_rgba(1, 1, "\0\0\0") }

    assert_equal "The given bytes don't match the width, height and channel count\n", wrong.message
    assert_equal "WrongDataSize", wrong.debug
    assert_equal "The given image is too big. DBus only has 32 bits for width / height\n",
      assert_raises(NotifyRust::ImageError::TooBig) { image.from_rgb(0x1000_0000, 1, "") }.message
    cant_open = assert_raises(NotifyRust::ImageError::CantOpen) { image.open("/no/such.png") }

    assert_match(/\ACan't open given path /, cant_open.message)
    assert_match(/\ACantOpen\(IoError\(/, cant_open.debug)
    from_image = assert_raises(NotifyRust::Error::Image) { notification.image("/no/such.png") }

    assert_match(/\ACan't open given path /, from_image.message)
    assert_match(/\AError \{ kind: Image\(CantOpen\(IoError\(/, from_image.debug)
    assert_equal %w[TooBig CantConvert], [NotifyRust::ImageError::TooBig.new.debug, NotifyRust::ImageError::CantConvert.new.debug]
    assert_nil NotifyRust::ImageError::CantOpen.new("x").debug
  end
end
