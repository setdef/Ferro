# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"
require "tmpdir"
require "zlib"

# Version, Image, and the handle's copy of its notification exist on Linux
# only, so the file runs there and nowhere else.
return unless NotifySuite::PLATFORM == :linux

# A class method that makes a new value answers an instance of its receiver
# (docs/contributors/design/translation.md, "A class method that makes a
# value"); Version's is Linux's.
class TestVersionSubclass < Minitest::Test
  include NotifySuite

  NotifyRust = Ferro::NotifyRust

  def test_version_from_str_on_a_subclass_answers_an_instance_of_it
    subclass = Class.new(NotifyRust::Version)
    parsed = subclass.from_str("1.3")

    assert_instance_of subclass, parsed
    assert_equal [1, 3], [parsed.major, parsed.minor]
  end
end

# A handle holds a copy of the notification (docs/contributors/design/translation.md,
# "A method that derives a value from an instance"), and the Linux handle shows
# one through the suite's server.
class TestHandleFinalizeSubclass < Minitest::Test
  include NotifySuite

  NotifyRust = Ferro::NotifyRust

  class NamedNotification < NotifyRust::Notification
  end

  # A handle holds a copy of the notification, not a Notification, so the
  # copy it answers is the crate's type.
  def test_finalize_on_a_handle_answers_a_notification
    require_server

    NamedNotification.new.summary("held").show do |handle|
      assert_instance_of NotifyRust::Notification, handle.finalize
      assert_equal "held", handle.finalize.summary
    end
  end
end

# Image is Linux's: notify-rust has it for the XDG backend alone.
class TestImageSubclass < Minitest::Test
  include NotifySuite

  NotifyRust = Ferro::NotifyRust

  PIXEL = "\xFF\x00\x00".b

  class NamedImage < NotifyRust::Image
  end

  # The class methods of Image that make one, each as the lambda that
  # calls it on the class it is given, with the path of a one-pixel PNG.
  CONSTRUCTORS = {
    from_rgb: -> (k, _path) { k.from_rgb(1, 1, PIXEL) },
    from_rgba: -> (k, _path) { k.from_rgba(1, 1, PIXEL + "\xFF".b) },
    open: -> (k, path) { k.open(path) },
  }.freeze

  CONSTRUCTORS.each do |name, make|
    define_method(:"test_image_#{name}_on_a_named_subclass_answers_an_instance_of_it") do
      with_png { |path| assert_instance_of NamedImage, make.call(NamedImage, path) }
    end

    define_method(:"test_image_#{name}_on_an_anonymous_subclass_answers_an_instance_of_it") do
      subclass = Class.new(NotifyRust::Image)

      with_png { |path| assert_instance_of subclass, make.call(subclass, path) }
    end

    define_method(:"test_image_#{name}_on_the_class_itself_answers_an_image") do
      with_png { |path| assert_instance_of NotifyRust::Image, make.call(NotifyRust::Image, path) }
    end
  end

  def test_an_image_of_a_subclass_is_frozen_and_equals_the_same_pixels
    image = NamedImage.from_rgb(1, 1, PIXEL)

    assert_predicate image, :frozen?
    assert_equal NotifyRust::Image.from_rgb(1, 1, PIXEL), image
    assert_equal NotifyRust::Image.from_rgb(1, 1, PIXEL).hash, image.hash
  end

  def test_dup_and_clone_answer_an_instance_of_the_receivers_class
    image = NamedImage.from_rgb(1, 1, PIXEL)

    assert_instance_of NamedImage, image.dup
    assert_instance_of NamedImage, image.clone
    assert_equal image, image.dup
  end

  private def with_png
    Dir.mktmpdir do |dir|
      path = File.join(dir, "pixel.png")
      chunk = lambda do |type, data|
        [data.bytesize].pack("N") + type + data + [Zlib.crc32(type + data)].pack("N")
      end
      File.binwrite(path, "\x89PNG\r\n\x1a\n".b + chunk.call("IHDR", [1, 1, 8, 2, 0, 0, 0].pack("NNCCCCC")) +
        chunk.call("IDAT", Zlib::Deflate.deflate("\0#{PIXEL}".b)) + chunk.call("IEND", ""))
      yield path
    end
  end
end
