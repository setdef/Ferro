# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

return unless NotifySuite::PLATFORM == :linux

# Image.open reads a file of each format that notify-rust's images feature
# asks the image crate for (image 0.25.10 Cargo.toml, default-formats),
# which ferro-image's library, whose image the extension uses, is built with. The image crate wrote each file
# here from the same two pixels, red and blue, but the DDS file, a header and
# one DXT1 block of red, since the crate only reads that format.
class TestImageFormats < Minitest::Test
  NotifyRust = Ferro::NotifyRust

  RED_AND_BLUE = NotifyRust::Image.from_rgb(2, 1, "\xFF\x00\x00\x00\x00\xFF".b)
  OPAQUE_RED_AND_BLUE = NotifyRust::Image.from_rgba(2, 1, "\xFF\x00\x00\xFF\x00\x00\xFF\xFF".b)

  # What each format's file opens as. JPEG loses a little of each color.
  OPENED = {
    "png" => RED_AND_BLUE,
    "jpg" => NotifyRust::Image.from_rgb(2, 1, "\xFE\x00\x02\x00\x02\xFF".b),
    "gif" => OPAQUE_RED_AND_BLUE,
    "webp" => RED_AND_BLUE,
    "bmp" => RED_AND_BLUE,
    "ico" => OPAQUE_RED_AND_BLUE,
    "tiff" => RED_AND_BLUE,
    "tga" => RED_AND_BLUE,
    "qoi" => RED_AND_BLUE,
    "ppm" => RED_AND_BLUE,
    "dds" => NotifyRust::Image.from_rgb(4, 4, "\xFF\x00\x00".b * 16),
  }.freeze

  # The formats whose pixels, of 16 or 32 bits a channel, the image crate
  # reads and notify-rust doesn't convert (src/image.rs:97-103).
  UNCONVERTED = %w[ff hdr exr].freeze

  # The files, by their extensions, which are how the image crate tells one
  # format from another.
  FILES = {
    "png" => <<~BASE64,
      iVBORw0KGgoAAAANSUhEUgAAAAIAAAABCAIAAAB7QOjdAAAAEklEQVR4AQEHAPj/AP8AAAAA/wcAAf9VNrrHAAAAAElFTkSuQmCC
    BASE64
    "jpg" => <<~BASE64,
      /9j/4AAQSkZJRgABAgAAAQABAAD/wAARCAABAAIDAREAAhEBAxEB/9sAQwAIBgYHBgUIBwcHCQkICgwUDQwLCwwZEhMPFB0aHx4d
      GhwcICQuJyAiLCMcHCg3KSwwMTQ0NB8nOT04MjwuMzQy/9sAQwEJCQkMCwwYDQ0YMiEcITIyMjIyMjIyMjIyMjIyMjIyMjIyMjIy
      MjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIy/8QAHwAAAQUBAQEBAQEAAAAAAAAAAAECAwQFBgcICQoL/8QAtRAAAgEDAwIEAwUF
      BAQAAAF9AQIDAAQRBRIhMUEGE1FhByJxFDKBkaEII0KxwRVS0fAkM2JyggkKFhcYGRolJicoKSo0NTY3ODk6Q0RFRkdISUpTVFVW
      V1hZWmNkZWZnaGlqc3R1dnd4eXqDhIWGh4iJipKTlJWWl5iZmqKjpKWmp6ipqrKztLW2t7i5usLDxMXGx8jJytLT1NXW19jZ2uHi
      4+Tl5ufo6erx8vP09fb3+Pn6/8QAHwEAAwEBAQEBAQEBAQAAAAAAAAECAwQFBgcICQoL/8QAtREAAgECBAQDBAcFBAQAAQJ3AAEC
      AxEEBSExBhJBUQdhcRMiMoEIFEKRobHBCSMzUvAVYnLRChYkNOEl8RcYGRomJygpKjU2Nzg5OkNERUZHSElKU1RVVldYWVpjZGVm
      Z2hpanN0dXZ3eHl6goOEhYaHiImKkpOUlZaXmJmaoqOkpaanqKmqsrO0tba3uLm6wsPExcbHyMnK0tPU1dbX2Nna4uPk5ebn6Onq
      8vP09fb3+Pn6/9oADAMBAAIRAxEAPwDyK7/4/J/+ujfzr9eyX/kWYf8AwQ/9JROb/wDIwr/45f8ApTP/2Q==
    BASE64
    "gif" => <<~BASE64,
      R0lGODlhAgABAIAAAAAAAAAAACH5BAgAAAAALAAAAAACAAEAgAAA//8AAAICDAoAOw==
    BASE64
    "webp" => <<~BASE64,
      UklGRmwAAABXRUJQVlA4TF8AAAAvAQAAAM1VICIC4YEEAAAAAACcvwAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAACgBxIA
      AAAAAHD+AQAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAICRCQA=
    BASE64
    "bmp" => <<~BASE64,
      Qk0+AAAAAAAAADYAAAAoAAAAAgAAAAEAAAABABgAAAAAAAgAAAAAAAAAAAAAAAAAAAAAAAAAAAD//wAAAAA=
    BASE64
    "ico" => <<~BASE64,
      AAABAAEAAgEAAAAAIABNAAAAFgAAAIlQTkcNChoKAAAADUlIRFIAAAACAAAAAQgGAAAA9CJ/igAAABRJREFUeAEBCQD2/wD/AAD/
      AAD//w/5A/2mLnBRAAAAAElFTkSuQmCC
    BASE64
    "tiff" => <<~BASE64,
      SUkqACoAAAABAAAAAQAAAAEAAAABAAAA/wAAAAD/CAAIAAgAAQABAAEADgAAAQQAAQAAAAIAAAABAQQAAQAAAAEAAAACAQMAAwAA
      AB4AAAADAQMAAQAAAAEAAAAGAQMAAQAAAAIAAAARAQQAAQAAABgAAAAVAQMAAQAAAAMAAAAWAQQAAQAAAAuLAgAXAQQAAQAAAAYA
      AAAaAQUAAQAAAAgAAAAbAQUAAQAAABAAAAAoAQMAAQAAAAEAAAA9AQMAAQAAAAEAAABTAQMAAwAAACQAAAAAAAAA
    BASE64
    "tga" => <<~BASE64,
      AAAKAAAAAAAAAAAAAgABABgggAAA/wD/AAA=
    BASE64
    "qoi" => <<~BASE64,
      cW9pZgAAAAIAAAABAwBaeQAAAAAAAAAB
    BASE64
    "ppm" => <<~BASE64,
      UDcKV0lEVEggMgpIRUlHSFQgMQpERVBUSCAzCk1BWFZBTCAyNTUKVFVQTFRZUEUgUkdCCkVOREhEUgr/AAAAAP8=
    BASE64
    "dds" => <<~BASE64,
      RERTIHwAAAAHEAAABAAAAAQAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
      ACAAAAAEAAAARFhUMQAAAAAAAAAAAAAAAAAAAAAAAAAAABAAAAAAAAAAAAAAAAAAAAAAAAAA+AD4AAAAAA==
    BASE64
    "ff" => <<~BASE64,
      ZmFyYmZlbGQAAAACAAAAAf//AAAAAP//AAAAAP////8=
    BASE64
    "hdr" => <<~BASE64,
      Iz9SQURJQU5DRQojIFJ1c3QgSERSIGVuY29kZXIKRk9STUFUPTMyLWJpdF9ybGVfcmdiZQoKLVkgMSArWCAyCoAAAIEAAICB
    BASE64
    "exr" => <<~BASE64,
      di8xAQICAABjaHVua0NvdW50AGludAAEAAAAAQAAAGNoYW5uZWxzAGNobGlzdAA3AAAAQgACAAAAAAAAAAEAAAABAAAARwACAAAA
      AAAAAAEAAAABAAAAUgACAAAAAAAAAAEAAAABAAAAAGNvbXByZXNzaW9uAGNvbXByZXNzaW9uAAEAAAABbGluZU9yZGVyAGxpbmVP
      cmRlcgABAAAAAmRpc3BsYXlXaW5kb3cAYm94MmkAEAAAAAAAAAAAAAAAAQAAAAAAAABwaXhlbEFzcGVjdFJhdGlvAGZsb2F0AAQA
      AAAAAIA/c2NyZWVuV2luZG93Q2VudGVyAHYyZgAIAAAAAAAAAAAAAABzY3JlZW5XaW5kb3dXaWR0aABmbG9hdAAEAAAAAACAP2Rh
      dGFXaW5kb3cAYm94MmkAEAAAAAAAAAAAAAAAAQAAAAAAAAB0eXBlAHN0cmluZwAKAAAAdGlsZWRpbWFnZXRpbGVzAHRpbGVkZXNj
      AAkAAABAAAAAQAAAAAAAjgEAAAAAAAAAAAAAAAAAAAAAAAAAAAAAFgAAAPsAgIAAAAOA/gAAA4D+v0EDgP2/QYA=
    BASE64
    "avif" => <<~BASE64,
      AAAAGGZ0eXBhdmlmAAAAAG1pZjFtaWFmAAAA0m1ldGEAAAAAAAAAIWhkbHIAAAAAAAAAAHBpY3QAAAAAAAAAAAAAAAAAAAAADnBp
      dG0AAAAAAAEAAAAeaWxvYwAAAABEAAABAAEAAAABAAAA8gAAADYAAAAjaWluZgAAAAAAAQAAABVpbmZlAgAAAAABAABhdjAxAAAA
      AFZpcHJwAAAAOGlwY28AAAAUaXNwZQAAAAAAAAACAAAAAQAAAAxhdjFDgT8AAAAAABBwaXhpAAAAAAMICAgAAAAWaXBtYQAAAAAA
      AAABAAEDAYIDAAAAPm1kYXQSAAoHP8AiEBDQbTIpZbo7RSUX+sAAIAAQAAAAAAAAAAAGx+wgrWz652Lr1Y6wEIEjwQlIrFg=
    BASE64
  }.transform_values { |text| text.unpack1("m") }.freeze

  # Opens the file whose extension is +extension+.
  private def opened(extension)
    Dir.mktmpdir("ferro-notify_rust-image") do |dir|
      path = File.join(dir, "image.#{extension}")
      File.binwrite(path, FILES.fetch(extension))
      NotifyRust::Image.open(path)
    end
  end

  def test_each_format_of_8_bits_a_channel_opens_as_its_pixels
    OPENED.each { |extension, image| assert_equal image, opened(extension), extension }
  end

  def test_a_format_of_more_bits_a_channel_is_read_and_not_converted
    UNCONVERTED.each { |extension| assert_raises(NotifyRust::ImageError::CantConvert, extension) { opened(extension) } }
  end

  # image's avif feature writes AVIF and doesn't read it.
  def test_an_avif_file_does_not_open
    error = assert_raises(NotifyRust::ImageError::CantOpen) { opened("avif") }

    assert_equal "The image format Avif is not supported", error.source.message
  end
end
