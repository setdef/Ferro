# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

#--
# SPDX-SnippetBegin
# SPDX-License-Identifier: MIT OR Apache-2.0
# SPDX-SnippetCopyrightText: 2013-2016 The rust-url developers
# SPDX-SnippetComment: Tests and examples ported from percent-encoding
#   2.3.2 src/lib.rs:232-238, :421-480
#++

# percent-encoding's percent_decode and percent_decode_str, with the
# crate's own tests and examples.
class TestPercentDecode < Minitest::Test
  PE = Ferro::PercentEncoding

  def test_percent_decode
    assert_equal "foo bar?", PE.percent_decode("foo%20bar%3f").decode_utf8
  end

  def test_percent_decode_str
    assert_equal "foo bar?", PE.percent_decode_str("foo%20bar%3f").decode_utf8
  end

  def test_percent_decode_collect
    assert_equal "foo bar?".bytes, PE.percent_decode("foo%20bar%3f").to_a
  end

  def test_percent_decode_cow
    assert_equal "foo bar?".b, PE.percent_decode("foo%20bar%3f").to_s
    assert_equal "foo bar?".b, PE.percent_decode("foo bar?").to_s
  end

  # The crate's test reads the Utf8Error's valid_up_to, 1, and error_len,
  # Some(1), which its Display text gives.
  def test_percent_decode_invalid_utf8
    error = assert_raises(Encoding::InvalidByteSequenceError) { PE.percent_decode("%00%9F%92%96").decode_utf8 }
    assert_equal "invalid utf-8 sequence of 1 bytes from index 1", error.message
  end

  def test_percent_decode_utf8_lossy
    assert_equal "💖", PE.percent_decode("%F0%9F%92%96").decode_utf8_lossy
  end

  def test_percent_decode_utf8_lossy_invalid_utf8
    assert_equal "\u0000\uFFFD\uFFFD\uFFFD", PE.percent_decode("%00%9F%92%96").decode_utf8_lossy
  end
end

#--
# SPDX-SnippetEnd
#++

# What the gem adds around the crate's iterator: Enumerator's protocol, the
# input it copies, the methods that use it up, and Ruby's copies.
class TestPercentDecodeInRuby < Minitest::Test
  include PercentEncodingSuite

  PE = Ferro::PercentEncoding

  def test_next_peek_size_hint_and_debug
    bytes = PE.percent_decode("%41b%")

    assert_equal [2, 5], bytes.size_hint
    assert_equal "PercentDecode { bytes: Iter([37, 52, 49, 98, 37]) }", bytes.debug
    assert_equal 0x41, bytes.next
    assert_equal "b".ord, bytes.peek
    assert_equal ["b".ord], bytes.peek_values
    assert_equal "b%".b, bytes.to_s
    assert_equal ["b".ord, "%".ord], bytes.to_a
    assert_raises(StopIteration) { bytes.next }
    assert_equal [0, 0], bytes.size_hint
    assert_equal [0x41], bytes.rewind.next_values
  end

  def test_decoding_reads_bytes_as_they_are_and_text_as_utf8
    assert_equal "\xE9".b, PE.percent_decode("%E9").to_s
    assert_equal Encoding::BINARY, PE.percent_decode("a").to_s.encoding
    assert_equal "é", PE.percent_decode_str("é".encode("ISO-8859-1")).decode_utf8
    assert_equal Encoding::UTF_8, PE.percent_decode("a").decode_utf8.encoding
  end

  def test_text_is_read_through_to_str
    text = Object.new
    def text.to_str = "a%20b"

    assert_equal "a b".b, PE.percent_decode_str(text).to_s
    assert_equal "a b".b, PE.percent_decode(text).to_s
  end

  def test_a_binary_string_is_text_where_every_byte_is_ascii
    assert_equal "a b".b, PE.percent_decode_str("a%20b".b).to_s
    assert_raises(EncodingError) { PE.percent_decode_str("\xC3\xA9".b) }
    assert_equal "\xC3\xA9".b, PE.percent_decode("\xC3\xA9".b).to_s
  end

  def test_the_iterator_reads_a_copy_of_its_input
    input = +"a%20b"
    bytes = PE.percent_decode(input)
    input.replace("zzz")
    GC.start

    assert_equal "a b".b, bytes.to_s
  end

  def test_decode_utf8_uses_the_iterator_up
    bytes = PE.percent_decode("a%20b")
    bytes.next

    assert_equal " b", bytes.decode_utf8
    error = assert_raises(IOError) { bytes.next }
    assert_equal "Ferro::PercentEncoding::PercentDecode consumed by decode_utf8", error.message
    assert_raises(IOError) { bytes.to_s }
    assert_raises(IOError) { bytes.decode_utf8_lossy }
    assert_raises(IOError) { bytes.dup }

    lossy = PE.percent_decode("a")
    lossy.decode_utf8_lossy
    assert_raises(IOError) { lossy.size_hint }
  end

  def test_a_decode_utf8_that_raises_uses_the_iterator_up_too
    bytes = PE.percent_decode("%FF")

    assert_raises(Encoding::InvalidByteSequenceError) { bytes.decode_utf8 }
    error = assert_raises(IOError) { bytes.decode_utf8_lossy }
    assert_equal "Ferro::PercentEncoding::PercentDecode consumed by decode_utf8", error.message
    assert_raises(IOError) { bytes.to_s }
    frozen = PE.percent_decode("%FF").freeze
    assert_raises(Encoding::InvalidByteSequenceError) { frozen.decode_utf8 }
    assert_equal "\uFFFD", frozen.decode_utf8_lossy
  end

  def test_a_frozen_iterator_is_not_used_up_and_refuses_to_move
    bytes = PE.percent_decode("a%20b").freeze

    assert_equal "a b", bytes.decode_utf8
    assert_equal "a b", bytes.decode_utf8_lossy
    assert_equal "a".ord, bytes.peek
    assert_raises(FrozenError) { bytes.next }
    assert_raises(FrozenError) { bytes.to_a }
    assert_raises(FrozenError) { bytes.rewind }
  end

  def test_a_copy_moves_on_its_own
    bytes = PE.percent_decode("ab")
    copy = bytes.dup

    assert_equal "a".ord, copy.next
    assert_equal "a".ord, bytes.next
    refute_equal bytes, copy
  end

  def test_wrong_arguments_raise_type_error
    assert_raises(TypeError) { PE.percent_decode(nil) }
    assert_raises(TypeError) { PE.percent_decode_str(1) }
    assert_raises(EncodingError) { PE.percent_decode_str("\xFF".dup.force_encoding("UTF-8")) }
    assert_raises(NoMethodError) { PE::PercentDecode.new }
  end

  def test_another_ractor_gets_a_copy_where_ruby_can_copy_one
    printed, errors, status = in_child(<<~RUBY)
      require "ferro/percent_encoding"
      fresh = Ferro::PercentEncoding.percent_decode("a%20b")
      started = Ferro::PercentEncoding.percent_decode("a%20b")
      started.next
      used_up = Ferro::PercentEncoding.percent_decode("a")
      used_up.decode_utf8
      [fresh, started, used_up].each do |bytes|
        ractor = Ractor.new { copy = Ractor.receive; [copy.to_a.pack("C*"), copy.rewind.to_a.pack("C*")] }
        ractor.send(bytes)
        print ractor.value.join(","), " ", bytes.to_s, ";"
      rescue Ractor::Error, TypeError, IOError => e
        print e.class, ";"
      end
    RUBY

    assert_predicate status, :success?, errors
    expected = (RUBY_VERSION < "4.1") ? "TypeError;TypeError;IOError;" : "a b,a b a b; b,a b  b;IOError;"
    assert_equal expected, printed
  end

  # Ruby 4.1 copies the native iterator through _dump_data on the original
  # and _load_data on an object it allocates, and Ruby 4.0 runs
  # initialize_copy. Each is driven here on every Ruby.
  def test_the_ractor_copy_hooks_copy_a_native_iterator
    native = PE.const_get(:Native)
    original = native.percent_decode("ab")
    native.percent_decode_next(original)
    snapshot = original.__send__(:_dump_data)
    moved = Class.instance_method(:allocate).bind_call(native::PercentDecode)

    assert_nil native.percent_decode_next(moved)
    moved.__send__(:_load_data, snapshot)

    assert Ractor.shareable?(snapshot)
    assert_equal 98, native.percent_decode_next(moved)
    assert_equal 98, native.percent_decode_next(original)
    assert_raises(FrozenError) { moved.freeze.__send__(:_load_data, snapshot) }
    assert_raises(TypeError) { original.dup }
  end

  def test_marshal_refuses_a_decoding
    error = assert_raises(TypeError) { Marshal.dump(PE.percent_decode("a")) }

    assert_equal "no _dump_data is defined for class Ferro::PercentEncoding::PercentDecode", error.message
  end

  def test_another_ractor_decodes
    printed, errors, status = in_child(<<~RUBY)
      require "ferro/percent_encoding"
      print Ractor.new { Ferro::PercentEncoding.percent_decode_str("a%20b").decode_utf8 }.value
    RUBY

    assert_predicate status, :success?, errors
    assert_equal "a b", printed
  end

  def test_a_copy_walks_itself_and_not_its_source
    bytes = PE.percent_decode("ab")

    [lambda(&:to_a), -> (copy) { copy.each.to_a }, -> (copy) { copy.each_with_index.to_a.map(&:first) }].each do |walk|
      copy = bytes.dup

      assert_equal [97, 98], walk.call(copy)
      assert_equal "".b, copy.to_s
      assert_equal "ab".b, bytes.to_s
    end
  end

  def test_a_copy_outlives_the_decoding_that_uses_its_source_up
    bytes = PE.percent_decode("ab")
    copy = bytes.dup
    bytes.decode_utf8
    frozen = PE.percent_decode("ab").freeze

    assert_equal [97, 98], copy.to_a
    assert_equal [97, 98], frozen.dup.to_a
    assert_raises(FrozenError) { frozen.clone.to_a }
  end

  # Ruby 4.1 restores a copy's instance variables after marshal_load, so
  # only a call of the hook shows what it makes by itself.
  def test_marshal_load_makes_a_whole_iterator_by_itself
    original = PE.percent_decode("a%20b")
    original.next
    copy = PE::PercentDecode.allocate
    copy.__send__(:marshal_load, original.dup.__send__(:marshal_dump))

    assert_equal [32, 98], copy.to_a
    assert_equal [97, 32, 98], copy.rewind.to_a
  end

  # Ruby answers these without reading the iterator, so using it up doesn't
  # refuse them.
  def test_a_used_up_iterator_answers_what_does_not_read_it
    bytes = PE.percent_decode("a")
    bytes.decode_utf8

    assert_nil bytes.size
    assert_includes bytes.inspect, "PercentDecode"
    assert_raises(IOError) { bytes.to_a }
  end
end
