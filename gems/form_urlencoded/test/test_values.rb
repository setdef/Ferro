# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# What Ferro::FormUrlencoded answers, checked against form_urlencoded 1.2.3's
# source.
class TestValues < Minitest::Test
  include FormUrlencodedSuite

  F = Ferro::FormUrlencoded

  def test_a_string_serializer_changes_its_target_in_place
    target = +"a=1"
    serializer = F::Serializer.new(target)
    serializer.append_pair("b", "2")

    assert_equal "a=1&b=2", target
    assert_same target, serializer.finish
    %i[clear append_pair append_key_only extend_pairs extend_keys_only].each do |method|
      arguments = { append_pair: %w[c 3], append_key_only: ["c"], extend_pairs: [[%w[c 3]]], extend_keys_only: [["c"]] }
      error = assert_raises(IOError, method.to_s) { serializer.public_send(method, *arguments.fetch(method, [])) }

      assert_equal "url::form_urlencoded::Serializer finished", error.message
    end
    error = assert_raises(IOError) { serializer.finish }

    assert_equal "url::form_urlencoded::Serializer double finish", error.message
    assert_same serializer, serializer.encoding_override(nil)
    assert_equal "a=1&b=2", target
    assert_raises(FrozenError) { F::Serializer.new("frozen").append_pair("a", "b") }
  end

  def test_serializer_new_and_for_suffix_take_an_object_that_answers_to_str
    target = Class.new do
      def initialize(string) = (@string = string)
      def to_str = @string
    end.new(+"a=1")
    finished = F::Serializer.new(target).append_pair("b", "2").finish

    assert_equal "a=1&b=2", finished
    assert_equal "a=1&b=2", target.to_str
    assert_equal "?q=1", F::Serializer.for_suffix(target.class.new(+"?"), 1).append_pair("q", "1").finish
    assert_raises(TypeError) { F::Serializer.new(nil) }
    assert_raises(TypeError) { F::Serializer.new(:a) }
  end

  # A target in form_urlencoded 1.2.3 is any T: Target (src/lib.rs:182-231).
  # The serializer calls as_mut_string once in for_suffix, to clamp the
  # start, and once for each operation, and finish once, from its own
  # finish, which answers what the target's finish answers.
  def test_a_serializer_takes_any_target_that_answers_as_mut_string_and_finish
    target = Class.new do
      attr_reader :body, :calls

      def initialize(body)
        @body = body
        @calls = []
      end

      def as_mut_string
        @calls << :as_mut_string
        @body
      end

      def finish
        @calls << :finish
        [:finished, @body]
      end
    end
    request = target.new(+"a=1")
    serializer = F::Serializer.new(request).append_pair("b", "2").extend_keys_only(%w[c d])

    assert_equal "a=1&b=2&c&d", request.body
    assert_equal %i[as_mut_string as_mut_string as_mut_string], request.calls
    assert_equal [:finished, "a=1&b=2&c&d"], serializer.finish
    assert_equal %i[as_mut_string as_mut_string as_mut_string finish], request.calls
    error = assert_raises(IOError) { serializer.finish }

    assert_equal "url::form_urlencoded::Serializer double finish", error.message
    assert_raises(IOError) { serializer.append_key_only("e") }
    assert_equal 4, request.calls.size
    suffix = target.new(+"/search?")
    F::Serializer.for_suffix(suffix, 99).append_pair("q", "ruby").clear.append_pair("q", "rust")

    assert_equal "/search?q=rust", suffix.body
  end

  def test_a_target_is_refused_with_type_error_unless_it_answers_the_protocol
    half = Class.new { def as_mut_string = +"" }.new
    error = assert_raises(TypeError) { F::Serializer.new(half) }

    assert_includes error.message, "as_mut_string and finish"
    numbered = Class.new do
      def as_mut_string = 1
      def finish = nil
    end.new
    error = assert_raises(TypeError) { F::Serializer.new(numbered) }

    assert_includes error.message, "as_mut_string must return a String, not Integer"
  end

  # form_urlencoded 1.2.3 src/lib.rs:247-259 pushes onto the target String
  # in place, so n calls cost what they write, not n times the target.
  def test_a_run_of_calls_appends_to_the_target_in_place
    target = +"a=#{'x' * 262_144}"
    size = target.bytesize
    serializer = F::Serializer.new(target)
    GC.start
    GC.disable
    before = GC.stat(:malloc_increase_bytes)
    100.times do |i|
      serializer.append_pair("k#{i}", "v").append_key_only("f")
      serializer.extend_pairs([%w[p q]]).extend_keys_only(["g"])
    end
    grown = GC.stat(:malloc_increase_bytes) - before
    GC.enable

    assert_operator grown, :<, size * 4, "400 calls allocated #{grown} bytes over a target of #{size}"
    assert_same target, serializer.finish
    assert_equal "a=#{'x' * 262_144}&k0=v&f&p=q&g&k1=v", target.byteslice(0, size + 18)
    assert_equal "&k99=v&f&p=q&g", target.byteslice(-14, 14)
  ensure
    GC.enable
  end

  def test_a_target_in_another_encoding_ends_in_utf8_with_its_text_kept
    binary = "a=1".b
    F::Serializer.new(binary).append_pair("b", "é")

    assert_equal "a=1&b=%C3%A9", binary
    assert_equal Encoding::UTF_8, binary.encoding
    latin1 = "é=1".encode("ISO-8859-1")
    F::Serializer.new(latin1).append_pair("b", "2").append_pair("c", "3")

    assert_equal "é=1&b=2&c=3", latin1
    assert_equal Encoding::UTF_8, latin1.encoding
  end

  # for_suffix counts its start in the String's own bytes, and form_urlencoded
  # works on the text in UTF-8, where the same character may start later.
  def test_a_start_after_a_wider_character_in_another_encoding_is_at_that_character
    latin1 = "é=1".encode("ISO-8859-1")
    serializer = F::Serializer.for_suffix(latin1, 3).append_pair("b", "2")

    assert_equal "é=1b=2", latin1
    assert_equal Encoding::UTF_8, latin1.encoding
    assert_same serializer, serializer.append_pair("c", "3")
    assert_equal "é=1b=2&c=3", latin1
    utf16 = "é=1".encode("UTF-16LE")
    F::Serializer.for_suffix(utf16, 6).append_pair("b", "2")

    assert_equal "é=1b=2", utf16
  end

  def test_clear_cuts_at_the_character_a_start_in_another_encoding_names
    latin1 = "?é".encode("ISO-8859-1")
    serializer = F::Serializer.for_suffix(latin1, 2).append_pair("a", "1")

    assert_equal "?éa=1", latin1
    assert_same serializer, serializer.clear
    assert_equal "?é", latin1
  end

  def test_a_start_inside_a_character_of_another_encoding_raises_encoding_error_and_leaves_the_target
    utf16 = "é=1".encode("UTF-16LE")
    serializer = F::Serializer.for_suffix(utf16, 1)

    assert_raises(EncodingError) { serializer.append_pair("b", "2") }
    assert_equal "é=1".encode("UTF-16LE"), utf16
    assert_equal Encoding::UTF_16LE, utf16.encoding
  end

  def test_a_target_that_is_not_valid_text_raises_encoding_error_and_stays_as_it_was
    broken = +"a=\xFF"

    assert_raises(EncodingError) { F::Serializer.new(broken).append_pair("b", "2") }
    assert_equal "a=\xFF".b, broken.b
  end

  def test_clear_after_appends_cuts_at_the_start_and_a_start_inside_a_character_is_refused
    target = +"?é"
    serializer = F::Serializer.for_suffix(target, 1).append_pair("a", "1")

    assert_equal "?é&a=1", target
    assert_same serializer, serializer.clear
    assert_equal "?", target
    inside = +"é"
    error = assert_raises(ArgumentError) { F::Serializer.for_suffix(inside, 1).clear }

    assert_equal "assertion failed: self.is_char_boundary(new_len)", error.message
    assert_equal "é", inside
  end

  def test_for_suffix_keeps_the_prefix
    target = +"?"
    F::Serializer.for_suffix(target, 1).append_pair("q", "1").append_key_only("flag").clear
      .append_pair("r", "2")

    assert_equal "?r=2", target
  end

  # form_urlencoded clamps a start past the end to the target's length,
  # once, and its serializer keeps that start. A Ruby caller can lengthen
  # the String afterwards, which Rust's borrow rules out; the start stays.
  def test_for_suffix_takes_a_start_past_the_end_as_the_end_and_keeps_it
    target = +"ab"
    serializer = F::Serializer.for_suffix(target, 3).append_pair("q", "1")

    assert_equal "abq=1", target
    target.replace("abcd")
    serializer.clear

    assert_equal "ab", target
  end

  def test_a_name_or_value_that_is_not_text_never_reaches_an_encoding_override
    seen = []
    bytes = lambda { |text|
      seen << text
      text.b
    }
    calls = {
      "append_pair" => -> (serializer, value) { serializer.append_pair("q", value) },
      "append_key_only" => -> (serializer, value) { serializer.append_key_only(value) },
      "extend_pairs" => -> (serializer, value) { serializer.extend_pairs([["a", "1"], ["q", value]]) },
      "extend_keys_only" => -> (serializer, value) { serializer.extend_keys_only(["a", value]) },
    }
    calls.each do |name, call|
      { nil => TypeError, :a => TypeError, 1 => TypeError, "\xFF".b => EncodingError }.each do |value, error|
        target = +"a=1"
        serializer = F::Serializer.new(target).encoding_override(bytes)
        assert_raises(error, "#{name}(#{value.inspect})") { call.call(serializer, value) }

        assert_empty seen, "#{name}(#{value.inspect})"
        assert_equal "a=1", target
      end
    end
  end

  def test_a_suffix_inside_a_character_is_refused_only_where_clear_would_panic
    target = +"é"
    serializer = F::Serializer.for_suffix(target, 1).append_pair("q", "1")

    assert_equal "é&q=1", target
    error = assert_raises(ArgumentError) { serializer.clear }

    assert_equal "assertion failed: self.is_char_boundary(new_len)", error.message
    assert_equal "é&q=1", target
    target = +"é"
    serializer = F::Serializer.for_suffix(target, 2)
    target.replace("aé")
    assert_raises(ArgumentError) { serializer.clear }
  end

  # form_urlencoded's Parse has an inherent method, into_owned
  # (src/lib.rs:95-100), so it is a subclass of Enumerator, as the
  # translation table's row for such an iterator type has it, with peek,
  # rewind, and StopIteration. Its next moves the iterator as Rust's does,
  # and Parse is Copy, so a walk with each goes over a copy from where next
  # stands, as a Rust for loop over a Copy iterator does, and leaves it there.
  def test_parse_is_an_enumerator_whose_next_moves_where_each_starts
    pairs = F.parse("a=1&&b=2&c")

    assert_kind_of Enumerator, pairs
    assert_equal [%w[a 1], %w[b 2], ["c", ""]], pairs.to_a
    assert_equal %w[a 1], pairs.next
    assert_equal [%w[b 2], ["c", ""]], pairs.to_a
    assert_equal [%w[b 2], ["c", ""]], pairs.to_a
    assert_equal %w[b 2], pairs.peek
    assert_equal [%w[b 2], ["c", ""]], pairs.to_a
    assert_equal [[%w[b 2], 0], [["c", ""], 1]], pairs.each_with_index.to_a
    assert_equal %w[b 2], pairs.next
    assert_equal [["c", ""]], pairs.next_values
    assert_raises(StopIteration) { pairs.next }
    assert_raises(StopIteration) { pairs.peek }
    assert_empty pairs.to_a
    pairs.rewind

    assert_equal [%w[a 1]], pairs.peek_values
    assert_equal %w[a 1], pairs.next
  end

  # Parse is Copy, so a copy starts where the original stands and moves
  # apart from it.
  def test_a_parse_copies_where_it_stands
    pairs = F.parse("a=1&b=2&c=3")
    pairs.next
    copy = pairs.dup

    assert_equal %w[b 2], copy.next
    assert_equal [[%w[c 3], 0]], copy.each_with_index.to_a
    assert_equal %w[b 2], pairs.peek
    clone = pairs.clone

    assert_equal [%w[b 2], %w[c 3]], clone.to_a
    assert_equal %w[b 2], clone.next
    assert_equal %w[b 2], pairs.next
    assert_equal [%w[c 3]], pairs.to_a
  end

  def test_parse_into_owned_enumerates_the_pairs_from_where_the_parse_stands
    pairs = F.parse("a=1&b=%C3%A9&c=3")
    pairs.next
    owned = pairs.into_owned

    assert_instance_of F::ParseIntoOwned, owned
    assert_kind_of Enumerator, owned
    assert_equal [%w[b é], %w[c 3]], owned.to_a
    assert_empty owned.to_a
    assert_raises(StopIteration) { owned.next }
    assert_raises(StopIteration) { owned.peek }
    assert_equal %w[b é], pairs.peek
    assert_equal [%w[b é], %w[c 3]], pairs.into_owned.to_a
    assert_equal %w[b é], pairs.next
    assert_equal [%w[c 3]], pairs.into_owned.to_a
    name, = pairs.into_owned.first

    refute_predicate name, :frozen?
  end

  # ParseIntoOwned is one iterator: a walk that stops early has moved it
  # past what it took, as a Rust loop over by_ref does, and peek leaves its
  # pair to come.
  def test_parse_into_owned_moves_as_it_is_walked
    owned = F.parse("a=1&b=2&c=3").into_owned

    assert_equal [%w[a 1]], owned.first(1)
    assert_equal [%w[b 2]], owned.peek_values
    assert_equal %w[b 2], owned.peek
    assert_equal [%w[b 2]], owned.next_values
    assert_equal [[%w[c 3], 0]], owned.each_with_index.to_a
  end

  # rewind starts again where the ParseIntoOwned was made, a pair the Parse
  # had peeked included, and each start yields Strings of its own.
  def test_parse_into_owned_rewinds_to_where_it_was_made
    pairs = F.parse("a=1&b=2")
    pairs.peek
    owned = pairs.into_owned
    owned.next.first << "!"
    owned.to_a

    assert_equal [%w[a 1], %w[b 2]], owned.rewind.to_a
    assert_equal [%w[a 1], %w[b 2]], owned.rewind.to_a
    assert_equal %w[a 1], pairs.peek
  end

  # next takes &mut self, so a frozen ParseIntoOwned is refused.
  def test_a_frozen_parse_into_owned_raises_frozen_error_without_moving
    %i[next peek to_a].each do |method|
      owned = F.parse("a=1&b=2").into_owned
      owned.freeze

      assert_raises(FrozenError, method.to_s) { owned.public_send(method) }
    end
  end

  # form_urlencoded 1.2.3's ParseIntoOwned derives nothing (src/lib.rs:102-104),
  # so neither Copy nor Clone gives a Rust caller a copy of one, and
  # the translation table's row for such a value has dup and clone raise.
  def test_parse_into_owned_refuses_a_copy
    owned = F.parse("a=1&b=2").into_owned

    assert_raises(TypeError) { owned.dup }
    assert_raises(TypeError) { owned.clone }
    assert_equal %w[a 1], owned.next
  end

  # ByteSerialize derives Debug and overrides size_hint (src/lib.rs:126,
  # :165-171), so it is a subclass of Enumerator too. It is neither Copy
  # nor Clone, so each walks the iterator itself, as a Rust for loop takes
  # it, and leaves it at the end, and a copy is refused. debug and size_hint
  # describe it where it stands; rewind starts a new byte_serialize over the
  # same input, as a Rust caller would.
  def test_byte_serialize_is_an_enumerator_with_the_crates_debug_and_size_hint
    chunks = F.byte_serialize("a b")

    assert_kind_of Enumerator, chunks
    assert_equal "ByteSerialize { bytes: [97, 32, 98] }", chunks.debug
    assert_equal [1, 3], chunks.size_hint
    assert_equal "a", chunks.next
    assert_equal "ByteSerialize { bytes: [32, 98] }", chunks.debug
    assert_equal [1, 2], chunks.size_hint
    assert_equal "+", chunks.peek
    assert_equal %w[+ b], chunks.to_a
    assert_raises(StopIteration) { chunks.next }
    assert_equal "ByteSerialize { bytes: [] }", chunks.debug
    assert_equal [0, 0], chunks.size_hint
    assert_empty chunks.to_a
    chunks.rewind

    assert_equal ["a"], chunks.next_values
    assert_equal ["+"], chunks.peek_values
    assert_equal [["+", 0], ["b", 1]], chunks.each_with_index.to_a
    assert_raises(TypeError) { chunks.dup }
    assert_raises(TypeError) { chunks.clone }
    assert_raises(TypeError) { F.byte_serialize("x").dup }
  end

  # Ruby's peek leaves an Enumerator where it stood, and form_urlencoded's
  # ByteSerialize has no peek, so a peeked slice is still to come:
  # size_hint and debug describe the iterator before it
  # (form_urlencoded 1.2.3 src/lib.rs:126, :165-171).
  def test_byte_serialize_size_hint_and_debug_count_a_peeked_slice
    chunks = F.byte_serialize("a b")

    assert_equal "a", chunks.peek
    assert_equal [1, 3], chunks.size_hint
    assert_equal "ByteSerialize { bytes: [97, 32, 98] }", chunks.debug
    assert_equal "a", chunks.next
    assert_equal "+", chunks.peek
    assert_equal [1, 2], chunks.size_hint
    assert_equal "ByteSerialize { bytes: [32, 98] }", chunks.debug
    assert_equal "+", chunks.next
    assert_equal "b", chunks.peek
    assert_equal [1, 1], chunks.size_hint
    assert_equal "ByteSerialize { bytes: [98] }", chunks.debug
    assert_equal "b", chunks.next
    assert_raises(StopIteration) { chunks.peek }
    assert_equal [0, 0], chunks.size_hint
    assert_equal "ByteSerialize { bytes: [] }", chunks.debug
  end

  def test_byte_serialize_reads_a_copy_of_its_input
    input = +"a b"
    chunks = F.byte_serialize(input)
    input << "&"

    assert_equal %w[a + b], chunks.to_a
    assert_raises(TypeError) { F.byte_serialize(nil) }
  end

  def test_form_urlencoded_parse_and_byte_serialize_take_bytes
    assert_equal [["�", "1"]], F.parse("%FF=1").to_a
    assert_equal [["�", ""]], F.parse("\xFF".b).to_a
    assert_equal "%FF", F.byte_serialize("\xFF".b).to_a.join
    assert_equal %w[bar + %26 + baz], F.byte_serialize("bar & baz").to_a
  end

  def test_form_urlencoded
    pairs = [["foo", "é&"], ["bar", ""], ["foo", "#"]]
    encoded = F::Serializer.new(+"").extend_pairs(pairs).finish

    assert_equal "foo=%C3%A9%26&bar=&foo=%23", encoded
    assert_equal pairs, F.parse(encoded).to_a
  end

  def test_form_serialize
    encoded = F::Serializer.new(+"").append_pair("foo", "é&").append_pair("bar", "")
      .append_pair("foo", "#").append_key_only("json").finish

    assert_equal "foo=%C3%A9%26&bar=&foo=%23&json", encoded
  end

  def test_form_urlencoded_encoding_override
    encoded = F::Serializer.new(+"").encoding_override(lambda(&:upcase))
      .append_pair("foo", "bar").append_key_only("xml").finish

    assert_equal "FOO=BAR&XML", encoded
  end

  # A target in form_urlencoded 1.2.3 is any T: Target, and a type whose
  # as_mut_string cannot lend a Ruby String writes the pairs itself, through
  # the private method that stands in for the trait, as ferro-url's UrlQuery
  # does (gems/form_urlencoded/docs/contributors/design.md, "Target and
  # AsRef<str>"). It gets each operation and what an encoding override gave
  # for it, and finishes through its finish, which may be private.
  def test_a_target_that_writes_the_pairs_itself_gets_each_operation
    target = Class.new do
      attr_reader :calls

      def initialize = (@calls = [])

      private def form_urlencoded_serialize(operation, encodings) = @calls << [operation, encodings]
      private def finish = :finished
    end.new
    serializer = F::Serializer.new(target).append_pair("a", "b").clear
    serializer.encoding_override(lambda(&:upcase)).extend_keys_only(["c"])

    assert_equal [
      [[:append_pair, "a", "b"], nil],
      [[:clear], nil],
      [[:extend_keys_only, ["c"]], [["c", "C"]]],
    ], target.calls
    assert_equal :finished, serializer.finish
    assert_equal 3, target.calls.size
    error = assert_raises(IOError) { serializer.append_key_only("d") }

    assert_equal "url::form_urlencoded::Serializer finished", error.message
  end

  def test_a_target_that_writes_the_pairs_itself_keeps_its_own_start
    calls = []
    target = Class.new do
      define_method(:form_urlencoded_serialize) { |operation, _| calls << operation }
      private :form_urlencoded_serialize

      def finish = nil
    end.new

    F::Serializer.for_suffix(target, 7).append_key_only("a")

    assert_equal [[:append_key_only, "a"]], calls
  end

  # url implements AsRef<str> for its Url (src/lib.rs:2866-2871), and where
  # the crate takes any AsRef<str>, a value answers the private method that
  # stands in for it, as ferro-url's Url does.
  def test_the_extend_methods_read_an_as_ref_str_through_its_private_method
    value = Class.new { private def form_urlencoded_as_ref_str = "a b" }.new

    assert_equal "a+b=1", F::Serializer.new(+"").extend_pairs([[value, "1"]]).finish
    assert_equal "a+b", F::Serializer.new(+"").extend_keys_only([value]).finish
    assert_raises(TypeError) { F::Serializer.new(+"").append_key_only(value) }
    assert_raises(TypeError) { F::Serializer.new(+"").append_pair(value, "1") }
  end

  # A method that lends a Serializer to a block, as ferro-url's
  # Url#query_pairs_mut does, ends the loan by drop, naming itself.
  def test_a_dropped_serializer_raises_io_error_naming_the_block_that_ended
    serializer = F::Serializer.new(+"")
    serializer.__send__(:drop, "Url#query_pairs_mut's block")
    [
      -> { serializer.append_pair("a", "b") },
      -> { serializer.clear },
      -> { serializer.finish },
      -> { serializer.encoding_override(nil) },
].each do |call|
      error = assert_raises(IOError) { call.call }

      assert_equal "url::form_urlencoded::Serializer dropped at the end of Url#query_pairs_mut's block", error.message
    end
  end

  def test_the_extend_methods_refuse_what_is_not_an_enumerable_with_type_error
    %i[extend_pairs extend_keys_only].each do |method|
      [nil, "a=1", 5, :a].each do |value|
        target = +"a=1"
        error = assert_raises(TypeError, "#{method}(#{value.inspect})") do
          F::Serializer.new(target).public_send(method, value)
        end

        assert_includes error.message, value.class.to_s, method.to_s
        assert_includes error.message, "Enumerable", method.to_s
        assert_equal "a=1", target
      end
    end
  end

  def test_the_extend_methods_take_any_object_that_enumerates
    assert_equal "a&b", F::Serializer.new(+"").extend_keys_only(%w[a b].each).finish
    assert_equal "a&b", F::Serializer.new(+"").extend_keys_only(Set["a", "b"]).finish
    assert_equal "a=1", F::Serializer.new(+"").extend_pairs({ "a" => "1" }.each).finish
  end

  def test_extend_pairs_refuses_an_item_that_is_not_a_pair
    error = assert_raises(TypeError) { F::Serializer.new(+"").extend_pairs(["a"]) }

    assert_equal "wrong element type String at 0 (expected array)", error.message
    error = assert_raises(ArgumentError) { F::Serializer.new(+"").extend_pairs([%w[a b c]]) }

    assert_equal "wrong array length at 0 (expected 2, was 3)", error.message
  end

  def test_an_encoding_override_must_be_callable_and_answer_a_string
    assert_raises(TypeError) { F::Serializer.new(+"").encoding_override(1) }
    assert_raises(TypeError) { F::Serializer.new(+"").encoding_override(-> (_) { 1 }).append_key_only("a") }
  end

  def test_a_serializers_encodings_are_computed_first_in_form_urlencodeds_order
    seen = []
    encoding = lambda { |text|
      seen << text
      text.upcase
    }
    target = +"x"
    serializer = F::Serializer.new(target).encoding_override(encoding).extend_pairs({ "a" => "b", "c" => "d" })

    assert_equal %w[a b c d], seen
    assert_equal "x&A=B&C=D", target
    error = assert_raises(RuntimeError) { serializer.encoding_override(-> (_) { raise "boom" }).append_pair("e", "f") }

    assert_equal "boom", error.message
    assert_equal "x&A=B&C=D", target
  end

  def test_an_encoding_override_gets_each_name_and_value_as_utf8_text
    seen = []
    bytes = lambda { |text|
      seen << text
      text.b
    }

    assert_equal "q=%C3%A9", F::Serializer.new(+"").encoding_override(bytes)
      .append_pair("q", "é".encode("ISO-8859-1")).finish
    assert_equal ["q", "é"], seen
    assert_equal [Encoding::UTF_8, Encoding::UTF_8], seen.map(&:encoding)
  end

  def test_a_serializer_refuses_a_copy
    serializer = F::Serializer.new(+"")
    expected = "can't copy Ferro::FormUrlencoded::Serializer: form_urlencoded's Serializer is not Clone"

    assert_equal expected, assert_raises(TypeError) { serializer.dup }.message
    assert_equal expected, assert_raises(TypeError) { serializer.clone }.message
    assert_raises(TypeError) { Marshal.dump(serializer) }
  end

  # next takes &mut self, so a frozen iterator is refused, and nothing moves
  # it (docs/contributors/design/translation.md, the &mut self row).
  def test_a_frozen_parse_raises_frozen_error_without_moving
    %i[next peek].each do |method|
      pairs = F.parse("a=1&b=2").freeze

      assert_raises(FrozenError, method.to_s) { pairs.public_send(method) }
      assert_equal [%w[a 1], %w[b 2]], pairs.to_a, method.to_s
    end
  end

  def test_a_frozen_byte_serialize_raises_frozen_error_without_moving
    %i[next peek to_a].each do |method|
      chunks = F.byte_serialize("a b").freeze

      assert_raises(FrozenError, method.to_s) { chunks.public_send(method) }
      assert_equal "ByteSerialize { bytes: [97, 32, 98] }", chunks.debug, method.to_s
    end
  end

  # Every method that writes takes &mut self (src/lib.rs:233-325).
  def test_a_frozen_serializer_writes_nothing
    calls = { clear: [], append_pair: %w[b 2], append_key_only: ["b"], extend_pairs: [[%w[b 2]]], extend_keys_only: [["b"]] }
    calls.each do |method, arguments|
      [+"a=1", "a=1".b].each do |target|
        serializer = F::Serializer.new(target).freeze

        assert_raises(FrozenError, method.to_s) { serializer.public_send(method, *arguments) }
        assert_equal "a=1".b, target.b, method.to_s
      end
    end
  end

  # What Rust doesn't compile runs nothing, the caller's iterator included.
  def test_a_frozen_serializer_reads_nothing_from_an_iterable
    %i[extend_pairs extend_keys_only].each do |method|
      items = Enumerator.new { flunk "#{method} read its argument" }

      assert_raises(FrozenError, method.to_s) { F::Serializer.new(+"").freeze.public_send(method, items) }
    end
  end

  # Each pair a Rust caller takes is its own (src/lib.rs:48-71), so what
  # one copy of a Parse answered changes nothing another answers.
  def test_copies_of_a_parse_do_not_share_a_peeked_pair
    pairs = F.parse("a=1")
    pairs.peek
    pairs.dup.next.first << "!"
    pairs.into_owned.first.last << "?"

    assert_equal %w[a 1], pairs.next
  end

  # ParseIntoOwned is neither Copy nor Clone (src/lib.rs:102-115), so next
  # moves the one iterator there is, and a walk yields what remains.
  def test_parse_into_owned_walks_from_where_next_left_it
    owned = F.parse("a=1&b=2").into_owned

    assert_equal %w[a 1], owned.next
    assert_equal [%w[b 2]], owned.to_a
  end

  # ParseIntoOwned is Send, so any one thread after another may call next.
  def test_parse_into_owned_next_may_come_from_another_thread
    owned = F.parse("a=1&b=2").into_owned

    assert_equal %w[a 1], owned.next
    assert_equal %w[b 2], Thread.new { owned.next }.value
  end

  # Peekable's pair is the caller's to change; every copy, walk, and
  # rewind decodes the pair anew from the crate's iterator.
  def test_a_change_to_a_peeked_pair_reaches_no_copy_or_walk
    pairs = F.parse("a=1")
    pair = pairs.peek
    owned = pairs.into_owned
    pair.first << "!"
    copies = {
      walk: pairs.to_a,
      dup: pairs.dup.to_a,
      clone: pairs.clone.to_a,
      into_owned: pairs.into_owned.to_a,
      made_before: owned.to_a,
      rewound: owned.rewind.to_a,
    }

    copies.each { |name, yielded| assert_equal [%w[a 1]], yielded, name.to_s }
    assert_same pair, pairs.next
  end

  # The crate's append_pair holds &mut self while it calls the encoding
  # override (src/lib.rs:251-259), so nothing else can finish it then.
  def test_a_finish_during_an_encoding_override_is_refused
    target = +""
    serializer = F::Serializer.new(target)
    serializer.encoding_override(lambda { |text|
      serializer.finish if text == "a"
      text.b
    })

    assert_raises(RuntimeError) { serializer.append_pair("a", "1") }
    assert_equal "", target
  end

  # Each of the crate's methods takes &mut self, so while one of them runs
  # code of the caller's, that code can call none of them.
  def test_a_serializer_is_lent_while_a_call_of_it_runs
    calls = {
      clear: [],
      append_pair: %w[b 2],
      append_key_only: ["b"],
      extend_pairs: [[%w[b 2]]],
      extend_keys_only: [["b"]],
      encoding_override: [nil],
      finish: [],
    }
    calls.each do |method, arguments|
      target = +"z"
      serializer = F::Serializer.new(target)
      items = Enumerator.new do |yielder|
        serializer.public_send(method, *arguments)
        yielder << "a"
      end

      error = assert_raises(RuntimeError, method.to_s) { serializer.extend_keys_only(items) }
      assert_equal "can't call a Serializer while another of its calls runs", error.message
      assert_equal "z", target, method.to_s
      assert_equal "z&c", serializer.append_key_only("c").finish, method.to_s
    end
  end

  # Another thread waits its turn, as for a Mutex around the crate's
  # serializer, and so writes after the call that runs.
  def test_a_second_thread_waits_for_the_call_that_runs
    target = +""
    serializer = F::Serializer.new(target)
    second = nil
    serializer.encoding_override(lambda { |text|
      if text == "a"
        second = Thread.new { serializer.append_key_only("c") }
        Thread.pass until second.stop?
      end
      text.b
    })
    serializer.append_key_only("a")
    second.join

    assert_equal "a&c", target
  end

  # A trap handler can't wait for a Mutex, so a call there takes a free
  # serializer without waiting.
  def test_a_serializer_writes_in_a_trap_handler
    printed, errors, status = in_child(<<~RUBY)
      require "ferro/form_urlencoded"
      serializer = Ferro::FormUrlencoded::Serializer.new(+"")
      written = nil
      trap("INT") { written = serializer.append_key_only("a").finish }
      Process.kill("INT", Process.pid)
      sleep 0.01 until written
      print written
    RUBY

    assert_predicate status, :success?, errors
    assert_equal "a", printed
  end

  # rewind starts from a copy of the iterator the Parse was made with, so
  # the iterator there stays at the first pair however often it goes back.
  def test_a_parse_rewinds_to_the_first_pair_every_time
    pairs = F.parse("a=1&b=2")
    3.times do
      assert_equal %w[a 1], pairs.next
      assert_equal %w[b 2], pairs.next
      pairs.rewind
    end
  end

  # extend_pairs and clear take &mut String of the target whether or not
  # they change it (src/lib.rs:233-239, :282-302).
  def test_a_call_that_changes_nothing_still_refuses_a_frozen_target
    assert_raises(FrozenError) { F::Serializer.new("a=1").extend_pairs([]) }
    assert_raises(FrozenError) { F::Serializer.for_suffix("a=1", 3).clear }
  end

  # String::truncate does nothing for a length past the end (src/lib.rs:233-239).
  def test_clear_of_a_target_shortened_past_the_start_changes_nothing
    target = +"abcdef"
    serializer = F::Serializer.for_suffix(target, 4)
    target.replace("ab")
    serializer.clear

    assert_equal "ab", target
  end

  # A slice past the end of a String would panic in Rust, so the native
  # layer refuses it, which no public method asks for.
  def test_the_native_slice_past_the_end_raises_range_error
    native = F.const_get(:Native)
    [[1, 2], [3, 0], [1, (2 ** 64) - 1]].each do |start, length|
      error = assert_raises(RangeError, "#{start}, #{length}") { native.slice_bytes("ab", start, length) }

      assert_equal "slice is past the end of the String", error.message
    end
  end

  # A target that writes the pairs itself still has to finish as one.
  def test_a_target_that_writes_the_pairs_itself_is_refused_without_finish
    target = Class.new { private def form_urlencoded_serialize(operation, encodings) = nil }.new
    error = assert_raises(TypeError) { F::Serializer.new(target) }

    assert_includes error.message, "as_mut_string and finish"
  end

  # A BasicObject answers none of the questions Kernel does, and is refused
  # as any other object of the wrong class is.
  def test_a_basic_object_is_refused_with_type_error
    basic = BasicObject.new
    lends_basic = BasicObject.new
    def lends_basic.as_mut_string = ::BasicObject.new
    def lends_basic.finish = nil
    answering_basic = -> (_) { BasicObject.new }
    calls = {
      encoding_override: -> { F::Serializer.new(+"").encoding_override(basic) },
      override_answer: -> { F::Serializer.new(+"").encoding_override(answering_basic).append_pair("a", "1") },
      new: -> { F::Serializer.new(basic) },
      for_suffix: -> { F::Serializer.for_suffix(basic, 0) },
      as_mut_string: -> { F::Serializer.new(lends_basic) },
      extend_pairs: -> { F::Serializer.new(+"").extend_pairs(basic) },
      pair: -> { F::Serializer.new(+"").extend_pairs([basic]) },
      name: -> { F::Serializer.new(+"").extend_pairs([[basic, "1"]]) },
      extend_keys_only: -> { F::Serializer.new(+"").extend_keys_only(basic) },
      key: -> { F::Serializer.new(+"").extend_keys_only([basic]) },
    }

    calls.each { |name, call| assert_raises(TypeError, name.to_s) { call.call } }
  end

  # A BasicObject that answers the methods a parameter asks for is taken.
  def test_a_basic_object_with_the_methods_is_taken
    override = BasicObject.new
    def override.call(text) = text.upcase
    items = BasicObject.new
    def items.each
      yield "b"
    end
    serializer = F::Serializer.new(+"").encoding_override(override)

    assert_equal "A&B", serializer.append_key_only("a").extend_keys_only(items).finish
  end

  # A proxy built on BasicObject answers respond_to? itself, and is asked,
  # as Ruby asks any object.
  def test_a_proxy_that_answers_respond_to_is_taken
    target = +""
    lender = Object.new
    lender.define_singleton_method(:as_mut_string) { target }
    lender.define_singleton_method(:finish) { target }
    serializer = F::Serializer.new(proxy(lender)).encoding_override(proxy(:upcase.to_proc))
    serializer.extend_keys_only(proxy(["a"]))

    assert_equal "A", target
  end

  # A proxy of a String says it is one, to is_a?, as String's own subclasses
  # do.
  def test_a_proxy_of_a_string_is_taken_where_a_string_is_asked_for
    target = +""
    lender = Object.new
    proxied = proxy(target)
    lender.define_singleton_method(:as_mut_string) { proxied }
    lender.define_singleton_method(:finish) { target }
    override = -> (text) { proxy(text.upcase) }
    F::Serializer.new(lender).encoding_override(override).append_key_only("a")

    assert_equal "A", target
  end

  # Ruby asks a respond_to? that takes the name alone with the name alone.
  def test_a_respond_to_that_takes_only_the_name_is_asked_with_it
    override = Class.new do
      def respond_to?(name) = name == :call || super

      def call(text) = text.upcase
    end

    assert_equal "A", F::Serializer.new(+"").encoding_override(override.new).append_key_only("a").finish
  end

  # A proxy built on BasicObject that passes every question and message on to
  # +object+.
  private def proxy(object)
    Class.new(BasicObject) do
      def initialize(object) = @object = object

      def respond_to?(name, include_private = false) = @object.respond_to?(name, include_private)

      def method_missing(name, ...) = @object.__send__(name, ...)
    end.new(object)
  end

  # next takes &mut self, so threads that share one iterator each get items
  # no other gets. The TracePoint hands over the GVL at each line.
  def test_threads_that_share_a_parse_each_get_their_own_pairs
    pairs = F.parse((0...200).map { |number| "k#{number}" }.join("&"))

    assert_equal pairs.to_a.sort, taken_by_threads("parse.rb") {
      pairs.peek
      pairs.next
    }.sort
  end

  def test_threads_that_share_a_parse_into_owned_each_get_their_own_pairs
    owned = F.parse((0...200).map { |number| "k#{number}" }.join("&")).into_owned
    pairs = taken_by_threads("parse_into_owned.rb") do
      owned.peek
      owned.next
    end

    assert_equal (0...200).map { |number| "k#{number}" }.sort, pairs.map(&:first).sort
  end

  def test_threads_that_walk_and_call_next_share_a_parse_into_owned
    owned = F.parse((0...200).map { |number| "k#{number}" }.join("&")).into_owned
    walked = Thread::Queue.new
    taken = taken_by_threads("parse_into_owned.rb") do
      owned.first(1).each { |pair| walked << pair }
      owned.next
    end
    pairs = taken + Array.new(walked.size) { walked.pop }

    assert_equal (0...200).map { |number| "k#{number}" }.sort, pairs.map(&:first).sort
  end

  def test_threads_that_share_a_byte_serialize_each_get_their_own_slices
    text = (0...100).map { |number| "k#{number}" }.join(" ")
    chunks = F.byte_serialize(text)
    taken = taken_by_threads("byte_serialize.rb") do
      chunks.peek
      chunks.next
    end

    assert_equal F.byte_serialize(text).to_a.sort, taken.sort
  end

  # Four threads that each take items with the block until the iterator
  # ends, with a thread switch at each line of the file +name+ of the gem's,
  # and all they took.
  private def taken_by_threads(name)
    switch = TracePoint.new(:line) { |point| Thread.pass if point.path.end_with?(name) }
    switch.enable
    Array.new(4) do
      Thread.new do
        taken = []
        loop { taken << yield }
        taken
      end
    end.flat_map(&:value)
  ensure
    switch.disable
  end

  # A walk that the block freezes stops before it moves past what it yielded.
  def test_a_byte_serialize_frozen_during_its_walk_loses_no_slice
    chunks = F.byte_serialize("a b")

    assert_raises(FrozenError) { chunks.each { chunks.freeze } }
    assert_equal "ByteSerialize { bytes: [32, 98] }", chunks.debug
  end

  # An exhausted walk moves nothing, and a frozen one is refused all the same.
  def test_a_frozen_exhausted_iterator_refuses_a_walk
    [F.parse("").into_owned, F.byte_serialize("")].each do |iterator|
      assert_raises(FrozenError, iterator.class.name) { iterator.freeze.to_a }
    end
  end

  # Rust's Peekable decodes an item once, so a peek of an item that an
  # earlier one answered costs nothing of the item's length.
  def test_a_peek_of_a_peeked_item_decodes_it_no_more
    long = "x" * 1_048_576
    iterators = {
      parse: F.parse("a=#{long}"),
      parse_into_owned: F.parse("a=#{long}").into_owned,
      byte_serialize: F.byte_serialize(long),
    }
    iterators.each do |name, iterator|
      peeked = iterator.peek
      GC.start
      GC.disable
      before = GC.stat(:malloc_increase_bytes)
      10.times { assert_same peeked, iterator.peek }
      grown = GC.stat(:malloc_increase_bytes) - before
      GC.enable

      assert_operator grown, :<, long.bytesize, "#{name}: 10 peeks allocated #{grown} bytes"
    end
  ensure
    GC.enable
  end

  # peek answers the item the iterator stands before, not one it has passed,
  # and next moves past it and answers the same object.
  def test_peek_and_next_answer_one_object_for_each_item
    [F.parse("a=1&b=2"), F.parse("a=1&b=2").into_owned, F.byte_serialize("a b")].each do |iterator|
      first = iterator.peek

      assert_same first, iterator.next, iterator.class.name
      second = iterator.peek

      refute_equal first, second, iterator.class.name
      assert_same second, iterator.next, iterator.class.name
    end
  end

  # peek takes &mut self to keep what it takes, so a frozen iterator
  # refuses a peek that has to take an item, at its end too, and answers one
  # it already has.
  def test_a_frozen_iterator_peeks_only_what_it_already_has
    makers = [
      -> (text) { F.parse(text) },
      -> (text) { F.parse(text).into_owned },
      -> (text) { F.byte_serialize(text) },
    ]
    makers.each do |make|
      exhausted = make.call("").freeze

      assert_raises(FrozenError, exhausted.class.name) { exhausted.peek }
      holding = make.call("a")
      item = holding.peek

      assert_same item, holding.freeze.peek
    end
  end

  # next takes &mut self, so a walk whose block freezes the iterator stops
  # before it moves past what it yielded.
  def test_a_parse_into_owned_frozen_during_its_walk_yields_no_more
    owned = F.parse("a=1&b=2").into_owned
    yielded = []

    assert_raises(FrozenError) do
      owned.each do |pair|
        yielded << pair
        owned.freeze
      end
    end
    assert_equal [%w[a 1]], yielded
  end

  # The crate's override answers bytes, so the gem takes a String alone, not
  # what only converts to one.
  def test_an_encoding_override_that_answers_no_string_is_refused_by_name
    converts = Class.new { def to_str = "a" }
    { 1 => Integer, nil => NilClass, converts.new => converts }.each do |answer, answered|
      target = +""
      serializer = F::Serializer.new(target).encoding_override(-> (_) { answer })
      error = assert_raises(TypeError) { serializer.append_key_only("a") }

      assert_equal "an encoding override must return a String, not #{answered}", error.message
      assert_empty target
    end
  end

  # Ruby asks an object that has no respond_to? by its methods and its
  # respond_to_missing?, never by method_missing, so a proxy that only
  # forwards answers for nothing.
  def test_a_proxy_that_does_not_say_it_responds_is_refused_with_type_error
    text = +""
    lender = Object.new
    lender.define_singleton_method(:as_mut_string) { text }
    lender.define_singleton_method(:finish) { text }
    lends_proxy = Object.new
    proxied = silent_proxy(text)
    lends_proxy.define_singleton_method(:as_mut_string) { proxied }
    lends_proxy.define_singleton_method(:finish) { text }
    override = silent_proxy(:upcase.to_proc)
    answers_proxy = -> (value) { silent_proxy(value.upcase) }
    calls = {
      override: -> { F::Serializer.new(+"").encoding_override(override) },
      target: -> { F::Serializer.new(silent_proxy(lender)) },
      lent: -> { F::Serializer.new(lends_proxy) },
      override_answer: -> { F::Serializer.new(+"").encoding_override(answers_proxy).append_key_only("a") },
      pairs: -> { F::Serializer.new(+"").extend_pairs(silent_proxy([%w[a 1]])) },
      keys: -> { F::Serializer.new(+"").extend_keys_only(silent_proxy(["a"])) },
    }

    calls.each { |name, call| assert_raises(TypeError, name.to_s) { call.call } }
  end

  # A finished serializer, and one a block has ended the loan of, are refused
  # for being frozen before anything else, as Rust has no &mut to them.
  def test_a_frozen_serializer_that_is_used_up_raises_frozen_error
    finished = F::Serializer.new(+"")
    finished.finish
    dropped = F::Serializer.new(+"")
    dropped.__send__(:drop, "a block")

    [finished.freeze, dropped.freeze].each do |serializer|
      [
        -> { serializer.append_key_only("a") },
        -> { serializer.clear },
        -> { serializer.finish },
        -> { serializer.encoding_override(1) },
      ].each { |call| assert_raises(FrozenError) { call.call } }
    end
  end

  # A trap handler that interrupts a call on its own thread is code that the
  # call runs, and a call in it can't have the serializer.
  def test_a_call_in_a_trap_handler_that_interrupts_a_call_raises_runtime_error
    printed, errors, status = in_child(<<~RUBY)
      require "ferro/form_urlencoded"
      serializer = Ferro::FormUrlencoded::Serializer.new(+"")
      raised = nil
      trap("INT") do
        serializer.append_key_only("trapped")
      rescue => e
        raised = e
      end
      serializer.encoding_override(lambda { |text|
        Process.kill("INT", Process.pid)
        sleep 0.01 until raised
        text.b
      })
      written = serializer.append_key_only("a").finish
      print raised.class, ": ", raised.message, "; ", written
    RUBY

    assert_predicate status, :success?, errors
    assert_equal "RuntimeError: can't call a Serializer while another of its calls runs; a", printed
  end

  private def silent_proxy(object)
    Class.new(BasicObject) do
      def initialize(object) = @object = object

      def method_missing(name, ...) = @object.__send__(name, ...)

      private def respond_to_missing?(_name, _include_private = false) = false
    end.new(object)
  end

  # A subclass of Serializer is made by the same class methods.
  def test_a_subclass_of_serializer_makes_instances_of_itself
    subclass = Class.new(F::Serializer)

    assert_instance_of subclass, subclass.new(+"")
    assert_instance_of subclass, subclass.for_suffix(+"", 0)
  end
end
