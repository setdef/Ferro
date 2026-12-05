# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: Apache-2.0
#++

require "test_helper"

# KdlIdentifier: the crate's readers, setters, parsing, and text, and what
# its derives give it (gems/kdl/docs/contributors/design.md, "Identifiers").
class TestIdentifier < Minitest::Test
  include KdlSuite

  Identifier = Ferro::Kdl::KdlIdentifier

  # The text miette panics with for an inclusive range over every usize,
  # which set_span refuses first (miette 7.6.0 src/protocol.rs:621-623).
  OVERFLOW = "length of inclusive range should fit in a usize"

  USIZE_MAX = (2 ** 64) - 1

  #--
  # SPDX-SnippetBegin
  # SPDX-License-Identifier: Apache-2.0
  # SPDX-SnippetCopyrightText: 2020 Kat Marchán
  # SPDX-SnippetComment: the parsing and formatting tests of kdl 6.7.1
  #   src/identifier.rs:179-226, ported
  #++

  def test_parsing
    plain = Identifier.parse("foo")

    assert_equal "foo", plain.value
    assert_equal "foo", plain.repr
    assert_equal 0...3, plain.span

    quoted = Identifier.from_str(%("foo\\"bar"))

    assert_equal %(foo"bar), quoted.value
    assert_equal %("foo\\"bar"), quoted.repr

    spaced = Identifier.parse(%("a b"))

    assert_equal "a b", spaced.value
    assert_equal %("a b"), spaced.repr
    assert_equal %("a b"), Ferro::Kdl::KdlNode.parse(%("a b" 1)).name.repr

    ["123", "   space   ", %("x)].each do |invalid|
      assert_raises(Kdl::KdlError, invalid) { Identifier.from_str(invalid) }
      assert_raises(Kdl::KdlError, invalid) { Identifier.parse(invalid) }
    end
  end

  def test_formatting
    assert_equal "foo", Identifier.from("foo").to_s
    assert_equal %("foo\\"bar"), Identifier.from(%(foo"bar)).to_s

    custom_repr = Identifier.from("foo")
    custom_repr.set_repr(%("foo/bar"))

    assert_equal %("foo/bar"), custom_repr.to_s
  end

  #--
  # SPDX-SnippetEnd
  #++

  def test_a_failed_parse_raises_the_error_kdl_returns
    error = assert_raises(Kdl::KdlError) { Identifier.parse("123") }

    assert_equal "123", error.input
    refute_empty error.diagnostics
    assert_instance_of Kdl::KdlDiagnostic, error.diagnostics.first
    assert_raises(Kdl::KdlError) { Identifier.parse("") }
  end

  def test_from_makes_an_identifier_with_no_repr_and_an_empty_span
    identifier = Identifier.from("foo bar")

    assert_equal "foo bar", identifier.value
    assert_nil identifier.repr
    assert_equal 0...0, identifier.span
    assert_equal %("foo bar"), identifier.to_s
  end

  def test_from_an_identifier_answers_that_identifier
    identifier = Identifier.from("a")

    assert_same identifier, Identifier.from(identifier)
  end

  def test_from_a_base_identifier_on_a_subclass_answers_an_instance_of_the_subclass
    subclass = Class.new(Identifier)
    identifier = Identifier.from("a b")
    copy = subclass.from(identifier)

    assert_instance_of subclass, copy
    assert_equal identifier, copy
    assert_equal %("a b"), copy.to_s
    assert_same copy, subclass.from(copy)
    assert_same copy, Identifier.from(copy)
  end

  def test_from_refuses_what_no_from_impl_stands_for
    [1, nil, :a, 1.5, [], true, Object.new].each do |wrong|
      assert_raises(TypeError, wrong.inspect) { Identifier.from(wrong) }
    end
  end

  def test_text_is_converted_to_utf8
    assert_equal "é", Identifier.from("é".encode("UTF-16LE")).value
    assert_equal Encoding::UTF_8, Identifier.from("é").value.encoding
    assert_raises(EncodingError) { Identifier.from("\xff".b) }
    assert_raises(TypeError) { Identifier.parse(nil) }
    assert_raises(TypeError) { Identifier.from_str(:a) }
  end

  def test_value_and_repr_answer_new_strings
    identifier = Identifier.parse("foo")

    refute_predicate identifier.value, :frozen?
    refute_same identifier.value, identifier.value
    refute_predicate identifier.repr, :frozen?
    refute_predicate identifier.to_s, :frozen?
  end

  def test_the_setters_change_the_identifier_and_answer_nil
    identifier = Identifier.parse("foo")

    assert_nil identifier.set_value("bar")
    assert_equal "bar", identifier.value
    assert_equal "foo", identifier.repr, "set_value keeps the repr, as the crate does"
    assert_equal "foo", identifier.to_s

    assert_nil identifier.set_repr(%("bar"))
    assert_equal %("bar"), identifier.repr
    assert_equal %("bar"), identifier.to_s

    assert_nil identifier.set_span(5)
    assert_equal 5...5, identifier.span
    assert_equal "bar", identifier.value
  end

  def test_clear_format_and_autoformat_drop_the_repr
    [:clear_format, :autoformat].each do |method|
      identifier = Identifier.parse(%("a"))

      assert_nil identifier.public_send(method)
      assert_nil identifier.repr
      assert_equal "a", identifier.value
      assert_equal "a", identifier.to_s
      assert_equal 0...3, identifier.span
    end
  end

  def test_a_setter_takes_text_as_a_string
    identifier = Identifier.from("a")

    assert_raises(TypeError) { identifier.set_value(1) }
    assert_raises(TypeError) { identifier.set_value(nil) }
    assert_raises(TypeError) { identifier.set_repr(:a) }
    assert_raises(TypeError) { identifier.set_repr(nil) }
    assert_equal "a", identifier.value
    identifier.set_value("é".encode("UTF-16LE"))

    assert_equal "é", identifier.value
    assert_raises(EncodingError) { identifier.set_value("\xff".b) }
  end

  def test_a_frozen_identifier_refuses_its_setters
    identifier = Identifier.from("a").freeze

    assert_raises(FrozenError) { identifier.set_value("b") }
    assert_raises(FrozenError) { identifier.set_repr("b") }
    assert_raises(FrozenError) { identifier.set_span(1) }
    assert_raises(FrozenError) { identifier.clear_format }
    assert_raises(FrozenError) { identifier.autoformat }
    assert_equal "a", identifier.value
  end

  def test_len_is_the_bytes_of_the_text
    assert_equal 3, Identifier.from("foo").len
    assert_equal 5, Identifier.from("a b").len
    assert_equal 2, Identifier.from("é").len
    assert_equal 2, Identifier.from("").len
    identifier = Identifier.from("foo")
    identifier.set_repr("é")

    assert_equal 2, identifier.len
  end

  def test_is_empty_is_true_only_for_text_with_no_bytes
    identifier = Identifier.from("")

    refute identifier.is_empty
    identifier.set_repr("")

    assert identifier.is_empty
    assert_equal 0, identifier.len
    refute Identifier.from("a").is_empty
  end

  def test_set_span_takes_an_integer_a_pair_or_a_range
    identifier = Identifier.from("a")
    {
      3 => 3...3,
      [3, 4] => 3...7,
      2...5 => 2...5,
      2..4 => 2...5,
      5...2 => 5...5,
      5..2 => 5...5,
      (0...0) => 0...0,
      [0, USIZE_MAX] => 0...USIZE_MAX,
      [USIZE_MAX, 0] => USIZE_MAX...USIZE_MAX,
      (0...USIZE_MAX) => 0...USIZE_MAX,
      (3..3) => 3...4,
    }.each do |span, expected|
      assert_nil identifier.set_span(span)
      assert_equal expected, identifier.span, "set_span(#{span.inspect})"
    end
  end

  def test_an_inclusive_range_over_every_usize_is_refused_with_the_panic_text
    identifier = Identifier.from("a")
    error = assert_raises(RangeError) { identifier.set_span(0..USIZE_MAX) }

    assert_equal OVERFLOW, error.message
    assert_equal 0...0, identifier.span
    identifier.set_span(1..USIZE_MAX)

    assert_equal 1...(USIZE_MAX + 1), identifier.span
  end

  def test_set_span_refuses_what_no_into_source_span_stands_for
    identifier = Identifier.from("a")
    [nil, "1", :a, 1.5, Object.new, Range.new(1, nil), Range.new(nil, 1), [1.5, 2], [1, nil], ["1", 2], (1.0..2.0), ("a".."b")]
      .each { |wrong| assert_raises(TypeError, wrong.inspect) { identifier.set_span(wrong) } }
    [[], [1], [1, 2, 3]].each { |wrong| assert_raises(ArgumentError, wrong.inspect) { identifier.set_span(wrong) } }
    [-1, [-1, 0], [0, -1], (-1..2), (0..-1), (-3...1), USIZE_MAX + 1, [USIZE_MAX + 1, 0], (0...(USIZE_MAX + 1))]
      .each { |wrong| assert_raises(RangeError, wrong.inspect) { identifier.set_span(wrong) } }
    assert_equal 0...0, identifier.span
  end

  def test_equality_is_value_and_repr_and_leaves_the_span_out
    one = Identifier.from("a")
    other = Identifier.from("a")
    other.set_span([4, 9])

    assert_equal one, other
    assert one.eql?(other)
    assert_equal one.hash, other.hash
    refute_equal one, Identifier.from("b")
    other.set_repr("a")

    refute_equal one, other
    refute one.eql?(other)
    refute_equal Identifier.parse("foo"), Identifier.from("foo")
    assert_equal Identifier.parse("foo"), Identifier.parse("foo")
  end

  def test_an_identifier_equals_no_other_class
    identifier = Identifier.from("a")

    refute_equal identifier, "a"
    refute_equal identifier, nil
    refute identifier.eql?("a")
  end

  def test_hash_agrees_with_eql_and_serves_as_a_key
    identifier = Identifier.from("a")
    table = { identifier => :found }

    assert_kind_of Integer, identifier.hash
    assert_equal :found, table[Identifier.from("a")]
    assert_nil table[Identifier.from("b")]
    assert_equal 1, [identifier, Identifier.from("a")].uniq.size
    refute_equal identifier.hash, Identifier.from("b").hash
    refute_equal identifier.hash, Identifier.parse("a").hash
  end

  def test_debug_is_the_crates_debug_text
    assert_equal %(KdlIdentifier { value: "a", repr: None, span: SourceSpan { offset: SourceOffset(0), length: 0 } }),
      Identifier.from("a").debug
    parsed = Identifier.parse("foo")

    assert_equal %(KdlIdentifier { value: "foo", repr: Some("foo"), span: SourceSpan { offset: SourceOffset(0), length: 3 } }),
      parsed.debug
  end

  def test_dup_and_clone_make_independent_identifiers
    identifier = Identifier.parse("foo")

    [identifier.dup, identifier.clone].each do |copy|
      assert_instance_of Identifier, copy
      assert_equal identifier, copy
      refute_same identifier, copy
      copy.set_value("bar")

      assert_equal "foo", identifier.value
      assert_equal "bar", copy.value
    end
  end

  def test_a_frozen_identifier_clones_frozen_and_dups_unfrozen
    identifier = Identifier.from("a").freeze

    assert_predicate identifier.clone, :frozen?
    refute_predicate identifier.dup, :frozen?
    identifier.dup.set_value("b")

    assert_equal "a", identifier.value
  end

  def test_a_frozen_identifier_is_shareable_after_any_setter
    identifier = Identifier.from("a")

    refute Ractor.shareable?(identifier)
    assert Ractor.shareable?(identifier.dup.freeze)
    [[:set_value, "b"], [:set_repr, "b"], [:set_span, 1], [:clear_format], [:autoformat]].each do |method, *arguments|
      identifier.public_send(method, *arguments)

      assert Ractor.shareable?(identifier.dup.freeze), method.to_s
    end
    assert Ractor.shareable?(Ractor.make_shareable(Identifier.from("a")))
  end

  def test_new_and_allocate_are_private
    assert_raises(NoMethodError) { Identifier.new(nil) }
    assert_raises(NoMethodError) { Identifier.allocate }
  end

  def test_to_s_is_not_to_str
    refute_respond_to Identifier.from("a"), :to_str
    refute_respond_to Identifier.from("a"), :to_ary
  end
end
