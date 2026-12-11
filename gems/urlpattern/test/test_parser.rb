# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"

# The crate's `parser` module (urlpattern 0.6.0 src/parser.rs):
# FULL_WILDCARD_REGEXP_VALUE, PartType, PartModifier, Part, Options, and
# parse_pattern_string.
class TestParser < Minitest::Test
  include UrlpatternSuite

  Urlpattern = Ferro::Urlpattern
  Type = Urlpattern::PartType
  Modifier = Urlpattern::PartModifier
  Syntax = Urlpattern::RegexSyntax
  Part = Urlpattern::Part
  ParserOptions = Urlpattern::Options

  # What the crate's `escape_regexp_string` asserts of its input
  # (src/parser.rs:77), as its panic words it.
  NOT_ASCII = "assertion failed: input.is_ascii()"

  def test_the_full_wildcard_regexp_value_is_the_crates
    assert_equal ".*", Urlpattern::FULL_WILDCARD_REGEXP_VALUE
    assert_predicate Urlpattern::FULL_WILDCARD_REGEXP_VALUE, :frozen?
  end

  def test_a_part_type_is_one_of_the_crates_four_values
    values = %i[FixedText Regexp SegmentWildcard FullWildcard].map { |name| Type.const_get(name) }

    assert_equal values, values.uniq
    assert(values.all? { |value| value.instance_of?(Type) && value.frozen? })
    assert_equal %i[FixedText FullWildcard Regexp SegmentWildcard], Type.constants.sort
    assert_raises(NoMethodError) { Type.new(:Other) }
  end

  def test_a_part_modifier_is_one_of_the_crates_four_values
    values = %i[None Optional ZeroOrMore OneOrMore].map { |name| Modifier.const_get(name) }

    assert_equal values, values.uniq
    assert(values.all? { |value| value.instance_of?(Modifier) && value.frozen? })
    assert_equal %i[None OneOrMore Optional ZeroOrMore], Modifier.constants.sort
    assert_raises(NoMethodError) { Modifier.new(:Other) }
  end

  # The crate's `Display` for PartModifier (src/parser.rs:143-152).
  def test_a_part_modifier_displays_as_the_crate_writes_it
    assert_equal ["", "?", "*", "+"], [Modifier::None, Modifier::Optional, Modifier::ZeroOrMore, Modifier::OneOrMore].map(&:to_s)
  end

  # The crate derives PartialEq and Eq on both, and no Hash, Clone, or
  # Copy (src/parser.rs:106, 115), so a value is equal to itself alone,
  # and no copy of it can be made.
  def test_the_values_are_equal_to_themselves_and_refuse_a_copy
    [Type::FixedText, Type::Regexp, Modifier::None, Modifier::OneOrMore].each do |value|
      assert_equal value, value
      assert_equal 1, { value => 1 }[value]
      expected = "can't copy #{value.class}: urlpattern's #{value.class.name.split('::').last} is not Clone"

      assert_equal expected, assert_raises(TypeError) { value.dup }.message
      assert_equal expected, assert_raises(TypeError) { value.clone }.message
      assert_equal expected, assert_raises(TypeError) { value.clone(freeze: false) }.message
      assert_equal expected, assert_raises(TypeError) { Marshal.dump(value) }.message
    end
    refute_equal Type::FixedText, Type::Regexp
    refute_equal Modifier::None, Modifier::Optional
  end

  # The crate's three presets (src/parser.rs:39-74).
  def test_the_presets_are_the_crates
    assert_equal [nil, "", Syntax::Rust, false], fields(ParserOptions.default)
    assert_equal [".", "", Syntax::Rust, false], fields(ParserOptions.hostname)
    assert_equal ["/", "/", Syntax::Rust, false], fields(ParserOptions.pathname)
  end

  def test_options_hold_the_crates_four_fields_in_its_order
    options = ParserOptions.new(delimiter_code_point: "-", prefix_code_point: "~", regex_syntax: Syntax::EcmaScript, ignore_case: true)

    assert_equal %i[delimiter_code_point prefix_code_point regex_syntax ignore_case], options.to_h.keys
    assert_equal ["-", "~", Syntax::EcmaScript, true], fields(options)
    assert_predicate options, :frozen?
    assert_predicate options.delimiter_code_point, :frozen?
    assert_equal "/", ParserOptions.default.with(delimiter_code_point: "/").delimiter_code_point
    assert_raises(ArgumentError) { ParserOptions.new(delimiter_code_point: nil) }
  end

  def test_options_check_each_field
    defaults = ParserOptions.default.to_h

    assert_raises(ArgumentError) { ParserOptions.default.with(delimiter_code_point: "ab") }
    assert_raises(ArgumentError) { ParserOptions.default.with(delimiter_code_point: "") }
    assert_raises(TypeError) { ParserOptions.default.with(delimiter_code_point: 1) }
    assert_raises(TypeError) { ParserOptions.default.with(prefix_code_point: nil) }
    assert_raises(TypeError) { ParserOptions.default.with(regex_syntax: :Rust) }
    assert_raises(TypeError) { ParserOptions.default.with(ignore_case: nil) }
    assert_equal defaults, ParserOptions.default.to_h
  end

  # The crate derives Debug and Clone, and no PartialEq or Hash
  # (src/parser.rs:30), so a value is equal to itself alone, and a copy is
  # Data's frozen one.
  def test_options_are_equal_to_themselves_alone
    options = ParserOptions.pathname

    assert_equal options, options
    refute_equal options, ParserOptions.pathname
    assert_equal 1, { options => 1 }[options]
    assert_nil({ options => 1 }[ParserOptions.pathname])
    assert_predicate options.dup, :frozen?
    refute_equal options, options.dup
  end

  # src/parser.rs:76-102. The crate leaves `/` alone, "a deviation from
  # spec", unless the syntax is ECMAScript.
  def test_escape_regexp_string_escapes_what_the_crate_does
    special = ".+*?^${}()[]|\\"

    assert_equal special.chars.map { |char| "\\#{char}" }.join, ParserOptions.default.escape_regexp_string(special)
    assert_equal "a\\.b\\+c/d\\\\e", ParserOptions.pathname.escape_regexp_string("a.b+c/d\\e")
    assert_equal "a\\/b", ParserOptions.default.with(regex_syntax: Syntax::EcmaScript).escape_regexp_string("a/b")
    assert_equal "plain-text_1", ParserOptions.default.escape_regexp_string("plain-text_1")
    assert_equal "", ParserOptions.default.escape_regexp_string("")
    assert_equal "\0", ParserOptions.default.escape_regexp_string("\0")
  end

  # The crate asserts that the text is ASCII, and the assertion ends the
  # process through magnus (src/parser.rs:77), so the gem refuses it first,
  # in the panic's own words. The Rust tests drive the real panic.
  def test_escape_regexp_string_refuses_text_that_is_not_ascii
    ["é", "a\u0080", "🙂", "日本"].each do |text|
      error = assert_raises(ArgumentError) { ParserOptions.pathname.escape_regexp_string(text) }

      assert_equal NOT_ASCII, error.message
    end
    assert_raises(TypeError) { ParserOptions.pathname.escape_regexp_string(nil) }
  end

  # src/parser.rs:108-122
  def test_the_segment_wildcard_is_a_negated_class_of_the_delimiter
    assert_equal ".+?", ParserOptions.default.generate_segment_wildcard_regexp
    assert_equal "[^/]+?", ParserOptions.pathname.generate_segment_wildcard_regexp
    assert_equal "[^\\.]+?", ParserOptions.hostname.generate_segment_wildcard_regexp
    assert_equal "[^-]+?", ParserOptions.default.with(delimiter_code_point: "-").generate_segment_wildcard_regexp
    assert_equal "[^\\/]+?", ParserOptions.pathname.with(regex_syntax: Syntax::EcmaScript).generate_segment_wildcard_regexp
  end

  # The same assertion, through the delimiter the crate escapes.
  def test_the_segment_wildcard_refuses_a_delimiter_that_is_not_ascii
    options = ParserOptions.default.with(delimiter_code_point: "é")
    error = assert_raises(ArgumentError) { options.generate_segment_wildcard_regexp }

    assert_equal NOT_ASCII, error.message
    assert_equal "é", options.delimiter_code_point
  end

  private def fields(options)
    options.to_h.values
  end

  def test_a_part_holds_the_crates_six_fields_in_its_order
    part = Part.new(kind: Type::Regexp, value: "\\d+", modifier: Modifier::OneOrMore, name: "id", prefix: "/", suffix: "-")

    assert_equal %i[kind value modifier name prefix suffix], part.to_h.keys
    assert_equal [Type::Regexp, "\\d+", Modifier::OneOrMore, "id", "/", "-"], part.to_h.values
    assert_predicate part, :frozen?
    assert_predicate part.value, :frozen?
    assert_equal "", part.with(name: String.new).name
    assert_raises(ArgumentError) { Part.new(kind: Type::Regexp) }
  end

  def test_a_part_checks_each_field
    part = Part.new(kind: Type::FixedText, value: "/", modifier: Modifier::None, name: "", prefix: "", suffix: "")

    assert_raises(TypeError) { part.with(kind: :FixedText) }
    assert_raises(TypeError) { part.with(modifier: "") }
    assert_raises(TypeError) { part.with(value: nil) }
    assert_raises(TypeError) { part.with(name: nil) }
    assert_raises(TypeError) { part.with(prefix: 1) }
    assert_raises(TypeError) { part.with(suffix: nil) }
  end

  # The crate derives only Debug for Part (src/parser.rs:154), so a part is
  # equal to itself alone.
  def test_a_part_is_equal_to_itself_alone
    fields = { kind: Type::FixedText, value: "/", modifier: Modifier::None, name: "", prefix: "", suffix: "" }
    part = Part.new(**fields)

    assert_equal part, part
    refute_equal part, Part.new(**fields)
    assert_equal 1, { part => 1 }[part]
    assert_predicate part.dup, :frozen?
  end

  # src/parser.rs:368-448, by the standard's "parse a pattern string".
  def test_a_pattern_string_is_cut_into_its_parts
    assert_equal [part(Type::FixedText, "/foo"), part(Type::SegmentWildcard, "", name: "id", prefix: "/")], hashes(parts("/foo/:id"))
    assert_equal [part(Type::FixedText, "/foo"), part(Type::SegmentWildcard, "", name: "id", prefix: "/", modifier: Modifier::Optional)], hashes(parts("/foo/:id?"))
    assert_equal [part(Type::FixedText, "/a"), part(Type::Regexp, "\\d+", name: "0", prefix: "/")], hashes(parts("/a/(\\d+)"))
    assert_equal [part(Type::FixedText, "/a"), part(Type::FullWildcard, "", name: "0", prefix: "/")], hashes(parts("/a/*"))
    assert_equal [part(Type::SegmentWildcard, "", name: "a", prefix: "/", modifier: Modifier::ZeroOrMore)], hashes(parts("/:a*"))
    assert_equal [part(Type::FixedText, "/b", modifier: Modifier::Optional)], hashes(parts("{/b}?"))
    found = hashes(parts("/a{-:b}+c"))

    assert_equal [part(Type::FixedText, "/a"), part(Type::SegmentWildcard, "", name: "b", prefix: "-", modifier: Modifier::OneOrMore), part(Type::FixedText, "c")], found
    assert_equal [], parts("")
  end

  def test_the_options_decide_what_a_group_is
    assert_equal [Type::Regexp], parts("/(.+?)").map(&:kind)
    assert_equal [Type::SegmentWildcard], parts("/([^/]+?)").map(&:kind)
    assert_equal [Type::FullWildcard], parts("/(.*)").map(&:kind)
    assert_equal [Type::FixedText, Type::SegmentWildcard], parts("/(.+?)", ParserOptions.default).map(&:kind)
    assert_equal [Type::SegmentWildcard], parts("/([^\\/]+?)", ParserOptions.pathname.with(regex_syntax: Syntax::EcmaScript)).map(&:kind)
    assert_equal [part(Type::FixedText, "a."), part(Type::SegmentWildcard, "", name: "b"), part(Type::FixedText, ".c")], hashes(parts("a.:b.c", ParserOptions.hostname))
  end

  def test_text_that_is_not_ascii_is_a_pattern_string_like_any_other
    assert_equal [part(Type::FixedText, "/é")], hashes(parts("/é"))
  end

  # The crate hands its callback each piece of text it writes into a part
  # (src/parser.rs:178-239): the fixed text, then a group's prefix and
  # suffix. It uses what the callback answers.
  def test_the_callback_encodes_each_piece_of_text_in_order
    seen = []
    found = parts("/foo/:id") do |text|
      seen << text
      text.upcase
    end

    assert_equal ["/foo", "/", ""], seen
    assert_equal [part(Type::FixedText, "/FOO"), part(Type::SegmentWildcard, "", name: "id", prefix: "/")], hashes(found)
    seen.clear
    parts("{a:b-}?c", ParserOptions.default) { |text| text.tap { seen << text } }

    assert_equal ["a", "-", "c"], seen
  end

  def test_the_callback_is_a_block_or_a_callable_and_not_both
    shout = :upcase.to_proc
    path = ParserOptions.pathname

    assert_equal "/FOO", Urlpattern.parse_pattern_string("/foo", path, shout).first.value
    assert_equal "/f00", Urlpattern.parse_pattern_string("/foo", path, -> (text) { text.tr("o", "0") }).first.value
    assert_equal "/FOO", Urlpattern.parse_pattern_string("/foo", path, method(:upcased)).first.value
    assert_raises(ArgumentError) { Urlpattern.parse_pattern_string("/foo", path, shout, &shout) }
    assert_raises(ArgumentError) { Urlpattern.parse_pattern_string("/foo", path) }
    assert_raises(TypeError) { Urlpattern.parse_pattern_string("/foo", path, 1) }
  end

  def test_the_callback_answers_a_string_or_raises_type_error
    assert_raises(TypeError) { parts("/foo") { nil } }
    assert_raises(TypeError) { parts("/foo") { 1 } }
    assert_equal "/foo", parts("/foo") { |text| Struct.new(:to_str).new(text) }.first.value
  end

  def test_an_exception_the_callback_raises_reaches_the_caller_unchanged
    boom = RuntimeError.new("boom")
    calls = 0
    raised = assert_raises(RuntimeError) do
      parts("/foo/:id") do |_text|
        calls += 1
        raise boom
      end
    end

    assert_same boom, raised
    assert_equal 1, calls
    crate_error = Error::BaseUrlRequired.new
    assert_same crate_error, assert_raises(Error::BaseUrlRequired) { parts("/foo") { raise crate_error } }
    assert_equal :stopped, parts("/foo") { break :stopped }
    assert_equal :thrown, catch(:out) { parts("/foo") { throw :out, :thrown } }
  end

  def test_a_pattern_string_the_crate_refuses_raises_the_crates_error
    assert_equal "parser error: pattern contains duplicate name a", assert_raises(Error::Parser) { parts("/:a/:a") }.message
    assert_equal "parser error: expected token Close, found '' of type End", assert_raises(Error::Parser) { parts("/{") }.message
    assert_equal "tokenizer error: invalid name; must be at least length 1 (at char 1)", assert_raises(Error::Tokenizer) { parts("/:") }.message
    assert_kind_of Error::Tokenizer, assert_raises(Error) { parts("/(?:a)") }
  end

  def test_the_arguments_are_checked_before_the_crate_is_called
    called = false
    assert_raises(TypeError) { Urlpattern.parse_pattern_string("/", Urlpattern::UrlPatternOptions.default) { called = true } }
    assert_raises(TypeError) { Urlpattern.parse_pattern_string(nil, ParserOptions.pathname) { called = true } }
    refute called
  end

  # The crate escapes the delimiter to build the segment wildcard, and
  # panics on one that is not ASCII (src/parser.rs:77, 112, 380), so the
  # gem refuses it before it calls the crate or the callback.
  def test_a_delimiter_that_is_not_ascii_is_refused_before_the_crate_or_the_callback
    called = false
    options = ParserOptions.pathname.with(delimiter_code_point: "é")
    error = assert_raises(ArgumentError) { Urlpattern.parse_pattern_string("/a", options) { called = true } }

    assert_equal NOT_ASCII, error.message
    refute called
  end

  # What `Part#to_h` answers for a part with these fields.
  private def part(kind, value, name: "", prefix: "", suffix: "", modifier: Modifier::None)
    { kind:, value:, modifier:, name:, prefix:, suffix: }
  end

  private def upcased(text)
    text.upcase
  end

  private def hashes(parts)
    parts.map(&:to_h)
  end

  private def parts(input, options = ParserOptions.pathname, &callback)
    Urlpattern.parse_pattern_string(input, options, &(callback || :itself.to_proc))
  end
end
