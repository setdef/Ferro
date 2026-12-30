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
#   2.3.2 src/lib.rs:29-38, :109-115, :128-134, :380-419
#++

# percent-encoding's percent_encode and utf8_percent_encode, with the
# crate's own tests and examples.
class TestPercentEncode < Minitest::Test
  PE = Ferro::PercentEncoding

  def test_the_crate_s_example
    fragment = PE::CONTROLS.add(" ".ord).add('"'.ord).add("<".ord).add(">".ord).add("`".ord)

    assert_equal "foo%20%3Cbar%3E", PE.utf8_percent_encode("foo <bar>", fragment).to_s
  end

  def test_percent_encode_accepts_ascii_set_ref
    assert_equal "foo bar?", PE.percent_encode("foo bar?", PE::AsciiSet::EMPTY).to_a.join
  end

  def test_percent_encode_collect
    assert_equal "foo%20bar%3F", PE.percent_encode("foo bar?", PE::NON_ALPHANUMERIC).to_a.join
    assert_equal "%00%01%02%03", PE.percent_encode("\x00\x01\x02\x03", PE::CONTROLS).to_a.join
  end

  def test_percent_encode_display
    assert_equal "foo%20bar%3F", PE.percent_encode("foo bar?", PE::NON_ALPHANUMERIC).to_s
  end

  def test_utf8_percent_encode_accepts_ascii_set_ref
    assert_equal "foo bar?", PE.utf8_percent_encode("foo bar?", PE::AsciiSet::EMPTY).to_a.join
  end

  def test_utf8_percent_encode
    assert_equal PE.percent_encode("foo bar?", PE::NON_ALPHANUMERIC), PE.utf8_percent_encode("foo bar?", PE::NON_ALPHANUMERIC)
  end
end

#--
# SPDX-SnippetEnd
#++

# What the gem adds around the crate's iterator: Enumerator's protocol, the
# sets and inputs it copies, and Ruby's copies and equality.
class TestPercentEncodeInRuby < Minitest::Test
  include PercentEncodingSuite

  PE = Ferro::PercentEncoding

  def test_next_peek_and_the_end
    slices = PE.utf8_percent_encode("foo bar?", PE::NON_ALPHANUMERIC)

    assert_equal "foo", slices.next
    assert_equal "%20", slices.peek
    assert_equal "%20bar%3F", slices.to_s
    assert_equal ["%20"], slices.peek_values
    assert_equal ["%20", "bar", "%3F"], slices.to_a
    assert_raises(StopIteration) { slices.next }
    assert_raises(StopIteration) { slices.peek }
    assert_equal "", slices.to_s
  end

  def test_rewind_starts_again
    slices = PE.percent_encode("a b", PE::NON_ALPHANUMERIC)

    assert_equal ["a", "%20", "b"], slices.to_a
    assert_equal [], slices.to_a
    assert_same slices, slices.rewind
    assert_equal ["a"], slices.next_values
  end

  def test_size_hint_and_debug
    slices = PE.percent_encode("a b", PE::NON_ALPHANUMERIC)

    assert_equal [1, 3], slices.size_hint
    slices.to_a

    assert_equal [0, 0], slices.size_hint
    assert_equal "PercentEncode { bytes: [97], ascii_set: AsciiSet { mask: [0, 0, 0, 0] } }",
      PE.percent_encode("a", PE::AsciiSet::EMPTY).debug
  end

  def test_bytes_past_ascii_are_always_encoded_and_the_string_s_encoding_is_read_as_given
    latin = "é".encode("ISO-8859-1")

    assert_equal "%E9", PE.percent_encode(latin, PE::AsciiSet::EMPTY).to_s
    assert_equal "%C3%A9", PE.percent_encode("é", PE::AsciiSet::EMPTY).to_s
    assert_equal "%C3%A9", PE.utf8_percent_encode(latin, PE::AsciiSet::EMPTY).to_s
    assert_raises(EncodingError) { PE.utf8_percent_encode("\xFF".dup.force_encoding("UTF-8"), PE::CONTROLS) }
  end

  def test_text_is_read_through_to_str
    text = Object.new
    def text.to_str = "a b"

    assert_equal "a%20b", PE.utf8_percent_encode(text, PE::NON_ALPHANUMERIC).to_s
    assert_equal "a%20b", PE.percent_encode(text, PE::NON_ALPHANUMERIC).to_s
  end

  def test_a_binary_string_is_text_where_every_byte_is_ascii
    assert_equal "a%20b", PE.utf8_percent_encode("a b".b, PE::NON_ALPHANUMERIC).to_s
    assert_raises(EncodingError) { PE.utf8_percent_encode("\xC3\xA9".b, PE::CONTROLS) }
    assert_equal "%C3%A9", PE.percent_encode("\xC3\xA9".b, PE::CONTROLS).to_s
  end

  def test_the_iterator_reads_copies_of_its_input_and_set
    input = +"a b"
    slices = PE.percent_encode(input, PE::CONTROLS.add(" ".ord))
    input.replace("zzz")
    GC.start

    assert_equal "a%20b", slices.to_s
  end

  def test_a_copy_moves_on_its_own_and_equality_follows_the_crate
    slices = PE.percent_encode("a b", PE::NON_ALPHANUMERIC)
    slices.next
    copy = slices.dup

    assert_equal slices, copy
    assert_equal "%20", copy.next
    refute_equal slices, copy
    assert_equal "%20", slices.next
    assert_equal slices, copy
    refute slices.eql?(copy)
    refute_equal PE.percent_encode("a", PE::CONTROLS), PE.percent_encode("a", PE::NON_ALPHANUMERIC)
    refute_equal PE.percent_encode("a", PE::CONTROLS), "a"
  end

  def test_a_frozen_iterator_refuses_to_move
    slices = PE.percent_encode("a", PE::CONTROLS).freeze

    assert_equal "a", slices.peek
    assert_equal "a", slices.to_s
    assert_raises(FrozenError) { slices.next }
    assert_raises(FrozenError) { slices.to_a }
    assert_raises(FrozenError) { slices.rewind }
  end

  def test_wrong_arguments_raise_type_error
    assert_raises(TypeError) { PE.percent_encode(nil, PE::CONTROLS) }
    assert_raises(TypeError) { PE.percent_encode("a", nil) }
    assert_raises(TypeError) { PE.utf8_percent_encode(1, PE::CONTROLS) }
    assert_raises(TypeError) { PE.utf8_percent_encode("a", PE::CONTROLS.debug) }
    assert_raises(NoMethodError) { PE::PercentEncode.new }
  end

  def test_another_ractor_gets_a_copy_where_ruby_can_copy_one
    printed, errors, status = in_child(<<~RUBY)
      require "ferro/percent_encoding"
      set = Ferro::PercentEncoding::NON_ALPHANUMERIC
      fresh = Ferro::PercentEncoding.percent_encode("a b", set)
      started = Ferro::PercentEncoding.percent_encode("a b", set)
      started.next
      frozen = Ferro::PercentEncoding.percent_encode("a b", set).freeze
      [fresh, started].each do |slices|
        ractor = Ractor.new { copy = Ractor.receive; [copy.to_a.join, copy.rewind.to_a.join] }
        ractor.send(slices)
        print ractor.value.join(","), " ", slices.to_s, ";"
      rescue Ractor::Error, TypeError => e
        print e.class, ";"
      end
      begin
        ractor = Ractor.new { copy = Ractor.receive; [copy.frozen?, copy.to_s].join(",") }
        ractor.send(frozen)
        print ractor.value
      rescue Ractor::Error, TypeError => e
        print e.class
      end
    RUBY

    assert_predicate status, :success?, errors
    assert_equal (RUBY_VERSION < "4.1") ? "TypeError;TypeError;TypeError" : "a%20b,a%20b a%20b;%20b,a%20b %20b;true,a%20b", printed
  end

  # Ruby 4.1 copies the native iterator through _dump_data on the original
  # and _load_data on an object it allocates, and Ruby 4.0 runs
  # initialize_copy. Each is driven here on every Ruby.
  def test_the_ractor_copy_hooks_copy_a_native_iterator
    native = PE.const_get(:Native)
    original = native.percent_encode("a b", PE::NON_ALPHANUMERIC)
    native.percent_encode_next(original)
    snapshot = original.__send__(:_dump_data)
    moved = Class.instance_method(:allocate).bind_call(native::PercentEncode)

    assert_nil native.percent_encode_next(moved)
    moved.__send__(:_load_data, snapshot)

    assert Ractor.shareable?(snapshot)
    assert_equal "%20", native.percent_encode_next(moved)
    assert_equal "%20", native.percent_encode_next(original)
    assert_raises(FrozenError) { moved.freeze.__send__(:_load_data, snapshot) }
    assert_raises(TypeError) { original.dup }
  end

  def test_marshal_refuses_an_encoding
    error = assert_raises(TypeError) { Marshal.dump(PE.percent_encode("a", PE::CONTROLS)) }

    assert_equal "no _dump_data is defined for class Ferro::PercentEncoding::PercentEncode", error.message
  end

  def test_another_ractor_encodes_with_a_shared_set
    printed, errors, status = in_child(<<~RUBY)
      require "ferro/percent_encoding"
      encoded = Ractor.new(Ferro::PercentEncoding::NON_ALPHANUMERIC) do |set|
        Ferro::PercentEncoding.utf8_percent_encode("a b", set).to_s
      end.value
      print encoded
    RUBY

    assert_predicate status, :success?, errors
    assert_equal "a%20b", printed
  end

  def test_a_copy_walks_itself_and_not_its_source
    slices = PE.percent_encode("a b", PE::NON_ALPHANUMERIC)

    [lambda(&:to_a), -> (copy) { copy.each.to_a }, -> (copy) { copy.each_with_index.to_a.map(&:first) }].each do |walk|
      copy = slices.dup

      assert_equal ["a", "%20", "b"], walk.call(copy)
      assert_equal "", copy.to_s
      assert_equal "a%20b", slices.to_s
    end
  end

  def test_a_copy_of_a_frozen_or_used_up_iterator_walks_what_is_left_of_it
    frozen = PE.percent_encode("a b", PE::NON_ALPHANUMERIC).freeze
    used_up = PE.percent_encode("a b", PE::NON_ALPHANUMERIC)
    used_up.to_a

    assert_equal ["a", "%20", "b"], frozen.dup.to_a
    assert_raises(FrozenError) { frozen.clone.to_a }
    assert_equal [], used_up.dup.to_a
    assert_equal ["a", "%20", "b"], used_up.dup.rewind.to_a
  end

  # Ruby 4.1 restores a copy's instance variables after marshal_load, so
  # only a call of the hook shows what it makes by itself.
  def test_marshal_load_makes_a_whole_iterator_by_itself
    original = PE.utf8_percent_encode("a b", PE::NON_ALPHANUMERIC)
    original.next
    copy = PE::PercentEncode.allocate
    copy.__send__(:marshal_load, original.dup.__send__(:marshal_dump))

    assert_equal ["%20", "b"], copy.to_a
    assert_equal ["a", "%20", "b"], copy.rewind.to_a
  end
end
