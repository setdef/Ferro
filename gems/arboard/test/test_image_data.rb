# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"
require "open3"
require "timeout"

# ImageData, a value with arboard's fields. desktop/test_image_data.rb sends
# images through a real clipboard, and the shapes ferro-arboard refuses before
# arboard sees them (arboard_can_draw in ext/ferro_arboard_core/src/images.rs).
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

  class NamedImage < Ferro::Arboard::ImageData
  end

  def test_new_and_brackets_answer_an_instance_of_the_receiver
    anonymous = Class.new(Ferro::Arboard::ImageData)

    [NamedImage, anonymous].each do |subclass|
      assert_instance_of subclass, subclass.new(width: 2, height: 1, bytes: RED_THEN_GREEN)
      assert_instance_of subclass, subclass[2, 1, RED_THEN_GREEN]
    end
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

  class PixelString < String
  end

  # Ruby's dup copies such a String through String#replace, which ends the
  # process for one of the longest length where lengths are 32 bits, so
  # ImageData copies it in the native layer instead of keeping it.
  def test_a_frozen_binary_string_of_a_subclass_is_copied
    pixels = PixelString.new(RED_THEN_GREEN).freeze

    image = Ferro::Arboard::ImageData.new(width: 2, height: 1, bytes: pixels)

    refute_same pixels, image.bytes
    assert_instance_of String, image.bytes
    assert_equal RED_THEN_GREEN, image.bytes
  end

  def test_a_frozen_binary_string_with_an_instance_variable_is_copied
    pixels = RED_THEN_GREEN.dup
    pixels.instance_variable_set(:@marked, true)
    pixels.freeze

    image = Ferro::Arboard::ImageData.new(width: 2, height: 1, bytes: pixels)

    refute_same pixels, image.bytes
    assert_empty image.bytes.instance_variables
    assert_equal RED_THEN_GREEN, image.bytes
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

  # Rust's compiler refuses a width or height that is no usize, and a bytes
  # that is no byte buffer, where the value is made, so the image raises
  # TypeError at ImageData.new, as a Ruby method does for an argument of the
  # wrong class. A Float or an object that only converts with to_int is no
  # usize either.
  def test_new_refuses_a_dimension_that_is_not_an_integer
    convertible = Object.new
    def convertible.to_int = 1

    [1.0, 1.9, Rational(1), "1", nil, convertible].each do |value|
      [{ width: value, height: 1 }, { width: 1, height: value }].each do |dimensions|
        error = assert_raises(TypeError) { Ferro::Arboard::ImageData.new(bytes: "abcd", **dimensions) }

        assert_equal "no implicit conversion of #{value.class} into Integer", error.message
      end
    end
    assert_raises(TypeError) { Ferro::Arboard::ImageData.new("1", 1, "abcd") }
  end

  def test_new_refuses_bytes_that_are_no_string
    { nil => "nil", 5 => "Integer", :abcd => "Symbol", [97] => "Array" }.each do |value, given|
      error = assert_raises(TypeError, value.inspect) { Ferro::Arboard::ImageData.new(width: 1, height: 1, bytes: value) }

      assert_equal "no implicit conversion of #{given} into String", error.message
    end
  end

  # A Ruby method that takes a String takes an object with to_str too, and
  # the image holds the String it converts to.
  def test_new_takes_bytes_that_convert_to_a_string
    convertible = Object.new
    def convertible.to_str = "abcd"

    image = Ferro::Arboard::ImageData.new(width: 1, height: 1, bytes: convertible)

    assert_equal "abcd".b, image.bytes
    assert_predicate image.bytes, :frozen?
  end

  # Data#with and Marshal make an image through initialize, so no image
  # holds a member of the wrong class.
  def test_no_copy_holds_a_member_of_the_wrong_class
    image = Ferro::Arboard::ImageData.new(width: 2, height: 1, bytes: RED_THEN_GREEN)

    assert_raises(TypeError) { image.with(width: "2") }
    assert_raises(TypeError) { image.with(height: 1.5) }
    assert_raises(TypeError) { image.with(bytes: 8) }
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

  # Ruby 4.0 on Windows, where a C long is 32 bits, builds no String past
  # 2**31 - 1 bytes, and ends the process in String#b, which copies one of
  # exactly that length, and in String#freeze, which raises ArgumentError for
  # one. ImageData must copy and freeze such bytes without either. A Ruby
  # with 64-bit lengths has no such limit, so the same test passes the
  # first length that does not fit a 32-bit signed length, 2**31, which it
  # copies as any other. The child process ends in Ruby itself, so each
  # String is made and copied in one, and its answer is checked here.
  #
  # The String's first and last bytes are 255 or 97 and the others zero.
  # String#* of one zero byte takes a zeroed buffer from calloc and writes
  # none of it (Ruby v4.0.10 string.c:2608-2620), so on Linux the child
  # holds almost none of a String of 2 GiB made this way, where one of "a"
  # holds all of it and takes a second to fill, and only a copy ImageData
  # writes costs its length. Windows still counts the whole buffer against
  # its commit limit.
  CHILD = <<~RUBY
    require "ferro/arboard"
    size = Integer(ARGV.fetch(0))
    binary = ARGV.fetch(1) == "binary"
    source = (binary ? "\\0".b : "\\0") * size
    source.setbyte(0, binary ? 255 : 97)
    source.setbyte(size - 1, binary ? 255 : 97)
    encoding = source.encoding
    bytes = Ferro::Arboard::ImageData.new(width: 1, height: 1, bytes: source).bytes
    puts [
      bytes.bytesize, bytes.encoding, bytes.frozen?, bytes.equal?(source), bytes.getbyte(0), bytes.getbyte(size - 1),
      source.frozen?, source.encoding == encoding, source.bytesize,
    ].inspect
  RUBY

  # The same, for into_owned_bytes of bytes given as the caller's own frozen
  # binary String. ImageData keeps such a String as it is, unless its
  # instance variable would make Ruby's dup copy it through String#replace,
  # which ends the process for one of the longest length where lengths are 32
  # bits. Kernel#freeze freezes it, as ImageData does, since String#freeze
  # raises ArgumentError for one that long on Ruby 4.0.
  OWNED_CHILD = <<~RUBY
    require "ferro/arboard"
    size = Integer(ARGV.fetch(0))
    source = "\\0".b * size
    source.setbyte(0, 255)
    source.setbyte(size - 1, 255)
    source.instance_variable_set(:@marked, true)
    Kernel.instance_method(:freeze).bind_call(source)
    owned = Ferro::Arboard::ImageData.new(width: 1, height: 1, bytes: source).into_owned_bytes
    puts [
      owned.bytesize, owned.encoding, owned.frozen?, owned.equal?(source), owned.getbyte(0), owned.getbyte(size - 1),
      source.frozen?, source.bytesize,
    ].inspect
  RUBY

  # Whether this Ruby's Strings are longer than a 32-bit long holds: asking
  # for a buffer of 2**62 bytes, more than any machine has, raises RangeError
  # at once on a Ruby whose lengths are 32 bits, and NoMemoryError on one whose
  # lengths are wider, before either allocates anything. (A buffer of 2**31
  # bytes would cost 2 GiB that the process keeps.)
  private def wide_strings?
    String.new(capacity: 2 ** 62)
    true
  rescue RangeError
    false
  rescue NoMemoryError
    true
  end

  USUAL_CHILD_LIMIT_SECONDS = 40

  # The child's output. The child holds gigabytes, so it runs under
  # TestWatchdog.exclusive_memory.
  private def copy_in_child(size, kind, program = CHILD)
    TestWatchdog.exclusive_memory(USUAL_CHILD_LIMIT_SECONDS) { |limit| run_copy_child(size, kind, program, limit) }
  end

  private def run_copy_child(size, kind, program, limit)
    lib = File.expand_path("../lib", __dir__)
    Open3.popen2e(RbConfig.ruby, "-I", lib, "-e", program, size.to_s, kind) do |input, output, waiter|
      input.close
      Timeout.timeout(limit) { [output.read.strip, waiter.value] }
    rescue Timeout::Error
      Process.kill(:KILL, waiter.pid)
      flunk "the child outlived #{limit} seconds for #{size} bytes"
    end
  end

  { "binary" => 255, "utf8" => 97 }.each do |kind, byte|
    define_method("test_the_longest_#{kind}_string_is_held_frozen_and_binary_without_ending_the_process") do
      size = wide_strings? ? 2 ** 31 : (2 ** 31) - 1

      output, status = copy_in_child(size, kind)

      assert_predicate status, :success?, "the child ended with #{status.inspect}: #{output}"
      assert_equal [size, Encoding::BINARY, true, false, byte, byte, false, true, size].inspect, output
    end
  end

  def test_into_owned_bytes_of_the_longest_frozen_string_with_an_instance_variable_copies_it_without_ending_the_process
    size = wide_strings? ? 2 ** 31 : (2 ** 31) - 1

    output, status = copy_in_child(size, "binary", OWNED_CHILD)

    assert_predicate status, :success?, "the child ended with #{status.inspect}: #{output}"
    assert_equal [size, Encoding::BINARY, false, false, 255, 255, true, size].inspect, output
  end
end
