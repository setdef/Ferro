# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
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

  def test_version_from_str_on_a_subclass_answers_an_instance_of_it
    skip_unless_platform(:linux)
    subclass = Class.new(NotifyRust::Version)
    parsed = subclass.from_str("1.3")

    assert_instance_of subclass, parsed
    assert_equal [1, 3], [parsed.major, parsed.minor]
  end

  def test_an_urgency_lookup_answers_the_predefined_value_whatever_the_receiver
    subclass = Class.new(NotifyRust::Urgency)

    assert_same NotifyRust::Urgency::Low, subclass.from(0)
    assert_same NotifyRust::Urgency::Normal, subclass.from(1)
  end
end

# finalize is a copy of the notification (notify-rust 4.19.0
# src/notification.rs:514-519), so on a Notification it answers an instance
# of the receiver's class, as dup and clone do; on a handle, the copy is of
# the notification the handle holds, so it answers a Notification
# (docs/contributors/design/translation.md, "A method that derives a value
# from an instance").
class TestFinalizeSubclass < Minitest::Test
  include NotifySuite

  NotifyRust = Ferro::NotifyRust

  class NamedNotification < NotifyRust::Notification
  end

  def test_finalize_on_a_named_subclass_answers_an_instance_of_it
    copy = NamedNotification.new.summary("a").finalize

    assert_instance_of NamedNotification, copy
    assert_equal "a", copy.summary
  end

  def test_finalize_on_an_anonymous_subclass_answers_an_instance_of_it
    subclass = Class.new(NotifyRust::Notification)

    assert_instance_of subclass, subclass.new.summary("a").finalize
  end

  def test_finalize_on_a_subclass_of_a_subclass_answers_an_instance_of_the_receivers_class
    deeper = Class.new(NamedNotification)

    assert_instance_of deeper, deeper.new.finalize
  end

  def test_finalize_on_the_class_itself_answers_a_notification
    assert_instance_of NotifyRust::Notification, NotifyRust::Notification.new.finalize
  end

  def test_finalize_on_an_instance_with_a_singleton_class_answers_its_class
    notification = NamedNotification.new
    notification.singleton_class.class_eval { def marker = :single }

    assert_instance_of NamedNotification, notification.finalize
    refute_respond_to notification.finalize, :marker
  end

  def test_a_copy_of_a_subclass_is_independent_of_its_receiver
    original = NamedNotification.new.summary("one")
    copy = original.finalize.summary("two")

    assert_equal %w[one two], [original.summary, copy.summary]
  end

  def test_a_copy_of_a_frozen_notification_is_not_frozen
    original = NamedNotification.new.summary("one").freeze

    refute_predicate original.finalize, :frozen?
  end

  def test_a_subclass_whose_initialize_takes_an_argument_still_finalizes
    subclass = Class.new(NotifyRust::Notification) do
      def initialize(label)
        super()
        @label = label
      end
    end

    assert_instance_of subclass, subclass.new("x").finalize
  end

  def test_the_native_finalize_refuses_a_class_that_is_not_a_notification
    error = assert_raises(TypeError) { NotifyRust::Notification.new.__send__(:native_finalize, String) }

    assert_match(/expected a subclass of Ferro::NotifyRust::Notification/, error.message)
  end

  # A handle holds a copy of the notification, not a Notification, so the
  # copy it answers is the crate's type.
  def test_finalize_on_a_handle_answers_a_notification
    skip_unless_platform(:linux)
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
