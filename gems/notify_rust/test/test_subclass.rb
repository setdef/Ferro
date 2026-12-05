# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"
require "tmpdir"
require "zlib"

# A class method that makes a new value answers an instance of its receiver,
# as Class#new does, and one that looks up a predefined value answers that
# value (docs/contributors/design/translation.md, "A class method that makes
# a value").
class TestSubclass < Minitest::Test
  include NotifySuite

  NotifyRust = Ferro::NotifyRust

  class NamedNotification < NotifyRust::Notification
  end

  def test_notification_default_on_a_named_subclass_answers_an_instance_of_it
    assert_instance_of NamedNotification, NamedNotification.default
  end

  def test_notification_new_on_an_anonymous_subclass_answers_an_instance_of_it
    subclass = Class.new(NotifyRust::Notification)

    assert_instance_of subclass, subclass.new
    assert_instance_of subclass, subclass.default
  end

  def test_an_urgency_lookup_answers_the_predefined_value_whatever_the_receiver
    subclass = Class.new(NotifyRust::Urgency)

    assert_same NotifyRust::Urgency::Low, subclass.from(0)
    assert_same NotifyRust::Urgency::Normal, subclass.from(1)
  end
end

# Image is Linux's: notify-rust has it for the XDG backend alone.
class TestImageSubclass < Minitest::Test
  include NotifySuite

  NotifyRust = Ferro::NotifyRust

  PIXEL = "\xFF\x00\x00".b

  def setup
    skip_unless_platform(:linux)
    # Image exists on Linux alone, so the named subclass is made here and
    # not in the class body, which every system loads.
    self.class.const_set(:NamedImage, Class.new(NotifyRust::Image)) unless self.class.const_defined?(:NamedImage, false)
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

# An instance of a subclass of a Hint variant, named or anonymous, answers
# the variant's methods as the variant's own instance does.
class TestHintSubclass < Minitest::Test
  include NotifySuite

  NotifyRust = Ferro::NotifyRust
  Hint = NotifyRust::Hint

  VARIANTS = {
    ActionIcons: [true],
    Category: ["a"],
    DesktopEntry: ["a"],
    ImagePath: ["a"],
    Resident: [true],
    SoundFile: ["a"],
    SoundName: ["a"],
    SuppressSound: [true],
    Transient: [true],
    X: [1],
    Y: [1],
    Urgency: [NotifyRust::Urgency::Low],
    Custom: %w[k v],
    CustomInt: ["k", 1],
  }.freeze

  VARIANTS.each do |name, given|
    define_method(:"test_hint_#{name.downcase}_instance_of_a_subclass_answers_the_variants_methods") do
      variant = Hint.const_get(name, false)
      parent = variant.new(*given)
      [Class.new(variant), Class.new(variant) { def self.name = "Named#{superclass.name.split('::').last}" }].each do |subclass|
        made = subclass.new(*given)

        assert_equal parent.debug, made.debug
        %i[as_bool as_i32 as_str].each do |reader|
          assert_equal [parent.public_send(reader)], [made.public_send(reader)], reader.to_s
        end
      end
    end
  end
end
