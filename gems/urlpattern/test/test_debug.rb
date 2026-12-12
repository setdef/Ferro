# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"

# `debug`, the crate's `Debug` text, which each type that derives it answers
# as Rust's `{:?}` formats it. Every expected text is what urlpattern 0.6.0
# printed for the same value.
class TestDebug < Minitest::Test
  include UrlpatternSuite

  NONE_INIT = "protocol: None, username: None, password: None, hostname: None, port: None, pathname: None, search: None, hash: None, base_url: None"
  URL = "Url { scheme: \"https\", cannot_be_a_base: false, username: \"\", password: None, host: Some(Domain(\"a.example\")), port: None, path: \"/b\", query: Some(\"c\"), fragment: Some(\"d\") }"

  def test_the_options_of_a_pattern
    assert_equal "UrlPatternOptions { regex_syntax: Rust, ignore_case: false }", Options.default.debug
    assert_equal "UrlPatternOptions { regex_syntax: EcmaScript, ignore_case: true }",
      Options.new(regex_syntax: Ferro::Urlpattern::RegexSyntax::EcmaScript, ignore_case: true).debug
  end

  def test_an_init_shows_each_field_as_rust_shows_an_option_of_a_string
    assert_equal "UrlPatternInit { #{NONE_INIT} }", Init.default.debug
    assert_equal "UrlPatternInit { #{NONE_INIT.sub('pathname: None', 'pathname: Some("/a\\"b#{")')} }", init(pathname: '/a"b#{').debug
  end

  def test_an_init_shows_its_base_url_as_the_url_crate_does
    base = Ferro::Url::Url.parse("https://a.example/b?c#d")

    assert_equal "UrlPatternInit { #{NONE_INIT.sub('base_url: None', "base_url: Some(#{URL})")} }", Init.default.with(base_url: base).debug
  end

  def test_a_match_input_names_its_variant_and_shows_its_field
    assert_equal "Init(UrlPatternInit { #{NONE_INIT} })", Input::Init.new(Init.default).debug
    assert_equal "Url(#{URL})", Input::Url.new(Ferro::Url::Url.parse("https://a.example/b?c#d")).debug
  end

  def test_a_component_result_shows_its_input_and_its_groups
    result = Ferro::Urlpattern::UrlPatternComponentResult

    assert_equal 'UrlPatternComponentResult { input: "/users/7", groups: {"id": Some("7")} }', result.new(input: "/users/7", groups: { "id" => "7" }).debug
    assert_equal 'UrlPatternComponentResult { input: "", groups: {} }', result.new(input: "", groups: {}).debug
    assert_equal 'UrlPatternComponentResult { input: "a\\"b", groups: {"x": None} }', result.new(input: 'a"b', groups: { "x" => nil }).debug
  end

  # Rust's HashMap has no order, so the crate's text shows the groups in
  # whichever order that map yields.
  def test_the_groups_of_a_component_result_appear_in_the_order_rust_gives_them
    result = Ferro::Urlpattern::UrlPatternComponentResult.new(input: "/x/y", groups: { "a" => "x", "b" => "y" })

    assert_includes [
      'UrlPatternComponentResult { input: "/x/y", groups: {"a": Some("x"), "b": Some("y")} }',
      'UrlPatternComponentResult { input: "/x/y", groups: {"b": Some("y"), "a": Some("x")} }',
    ], result.debug
  end

  def test_a_result_shows_each_component_in_the_order_of_the_crates_fields
    none = 'UrlPatternComponentResult { input: "", groups: {"0": Some("")} }'
    result = pattern(pathname: "/:a").exec(init_input(pathname: "/x"))
    expected = [none, none, none, none, none, 'UrlPatternComponentResult { input: "/x", groups: {"a": Some("x")} }', none, none]
    fields = %w[protocol username password hostname port pathname search hash]

    assert_equal "UrlPatternResult { #{fields.zip(expected).map { |name, text| "#{name}: #{text}" }.join(', ')} }", result.debug
  end

  # The crate's own errors, from the inputs it refuses.
  def test_each_error_variant_shows_as_the_crate_prints_it
    {
      { pathname: "/:" } => "Tokenizer(InvalidName, 1)",
      { pathname: "/\\" } => "Tokenizer(IncompleteEscapeCode, 1)",
      { pathname: "/(?:a)" } => 'Tokenizer(InvalidRegex("must not start with ?, and may only contain ascii"), 1)',
      { pathname: "/:a/:a" } => 'Parser(DuplicateName("a"))',
      { pathname: "/{" } => 'Parser(ExpectedToken(Close, End, ""))',
      { pathname: "/(\\1)" } => "RegExp(())",
      { hostname: "a b" } => "Url(InvalidDomainCharacter)",
    }.each do |fields, expected|
      assert_equal expected, assert_raises(Error) { pattern(**fields) }.debug
    end
    assert_equal "BaseUrlRequired", assert_raises(Error) { Init.parse_constructor_string(String, "/users", nil) }.debug
  end

  def test_a_variant_built_by_hand_shows_as_the_crate_prints_it
    assert_equal "BaseUrlWithInit", Error::BaseUrlWithInit.new.debug
    assert_equal "Tokenizer(InvalidName, 3)", Error::Tokenizer.new(:InvalidName, 3).debug
    assert_equal "RegExp(())", Error::RegExp.new(nil).debug
    assert_equal "Url(EmptyHost)", Error::Url.new(Ferro::Url::ParseError::EmptyHost.new).debug
  end

  def test_a_string_in_an_error_is_quoted_as_rust_quotes_it
    assert_equal 'Tokenizer(InvalidRegex("a\\"b#{\\n"), 0)', Error::Tokenizer.new({ InvalidRegex: "a\"b\#{\n" }, 0).debug
    assert_equal 'Parser(DuplicateName("\\u{301}\\\\"))', Error::Parser.new({ DuplicateName: "\u0301\\" }).debug
    assert_equal 'Parser(ExpectedToken(Open, Char, "é"))', Error::Parser.new({ ExpectedToken: [:Open, :Char, "\u00e9"] }).debug
  end

  def test_an_url_error_of_a_parse_error_with_no_debug_has_none
    assert_nil Error::Url.new(Ferro::Url::ParseError.new("made by hand")).debug
  end

  def test_the_presets_of_the_parsers_options
    options = Ferro::Urlpattern::Options

    assert_equal 'Options { delimiter_code_point: None, prefix_code_point: "", regex_syntax: Rust, ignore_case: false }', options.default.debug
    assert_equal 'Options { delimiter_code_point: Some(\'.\'), prefix_code_point: "", regex_syntax: Rust, ignore_case: false }', options.hostname.debug
    assert_equal 'Options { delimiter_code_point: Some(\'/\'), prefix_code_point: "/", regex_syntax: Rust, ignore_case: false }', options.pathname.debug
  end

  def test_the_parsers_options_show_a_character_and_a_string_as_rust_does
    options = Ferro::Urlpattern::Options.new(
      delimiter_code_point: "é", prefix_code_point: 'a"', regex_syntax: Ferro::Urlpattern::RegexSyntax::EcmaScript, ignore_case: true
    )

    assert_equal 'Options { delimiter_code_point: Some(\'é\'), prefix_code_point: "a\\"", regex_syntax: EcmaScript, ignore_case: true }', options.debug
  end

  def test_a_part_type_and_a_part_modifier_show_their_variants
    types = %i[FixedText Regexp SegmentWildcard FullWildcard]
    modifiers = %i[None Optional ZeroOrMore OneOrMore]

    assert_equal types.map(&:to_s), types.map { |name| Ferro::Urlpattern::PartType.const_get(name).debug }
    assert_equal modifiers.map(&:to_s), modifiers.map { |name| Ferro::Urlpattern::PartModifier.const_get(name).debug }
  end

  def test_the_parts_of_a_pattern_string
    parts = Ferro::Urlpattern.parse_pattern_string("/users/:id(\\d+)?", Ferro::Urlpattern::Options.pathname, &:itself)

    assert_equal [
      'Part { kind: FixedText, value: "/users", modifier: None, name: "", prefix: "", suffix: "" }',
      'Part { kind: Regexp, value: "\\\\d+", modifier: Optional, name: "id", prefix: "/", suffix: "" }',
    ], parts.map(&:debug)
  end

  Inner = Ferro::Urlpattern::InnerMatcher
  Ecma = Ferro::Urlpattern::Quirks::EcmaRegexp

  # A regular expression of the caller's own class, which Rust has no
  # `Debug` for.
  class Callers
    def self.syntax = Ferro::Urlpattern::RegexSyntax::Rust

    def self.parse(pattern, _flags, _force_eval) = new(pattern)

    attr_reader :pattern_string

    def initialize(pattern)
      @pattern_string = pattern
    end

    def matches(text) = Regexp.new(pattern_string).match(text)&.captures
  end

  def inner_matcher_of(pathname)
    pattern(pathname:).pathname.matcher.inner
  end

  def test_each_inner_matcher_shows_its_variant_and_its_fields
    assert_equal 'Literal { literal: "/a" }', inner_matcher_of("/a").debug
    assert_equal "SingleCapture { filter: Some('/'), allow_empty: false }", inner_matcher_of("/users/:id").debug
    assert_equal 'RegExp { regexp: Ok(Regex("^(?:/(\\\\d+))$")) }', inner_matcher_of("/(\\d+)").debug
  end

  def test_an_inner_matcher_built_by_hand_shows_as_the_crate_prints_it
    assert_equal "SingleCapture { filter: None, allow_empty: true }", Inner::SingleCapture.new(filter: nil, allow_empty: true).debug
    assert_equal "RegExp { regexp: Err(RegExp(())) }", Inner::RegExp.new(regexp: nil).debug
  end

  def test_a_matcher_shows_its_fields
    expected = "Matcher { prefix: \"/users/\", suffix: \"\", inner: SingleCapture { filter: Some('/'), allow_empty: false }, ignore_case: false }"

    assert_equal expected, pattern(pathname: "/users/:id").pathname.matcher.debug
  end

  def test_a_matcher_that_holds_no_regular_expression_is_the_default_types
    ecma = Pattern.parse(init(pathname: "/a"), Options.default, regexp: Ecma)

    assert_equal 'Literal { literal: "/a" }', ecma.pathname.matcher.inner.debug
    assert_equal 'Matcher { prefix: "", suffix: "", inner: Literal { literal: "/a" }, ignore_case: false }', ecma.pathname.matcher.debug
  end

  def test_an_inner_matcher_and_a_matcher_of_ecma_regexp_or_a_callers_class_have_no_debug
    regex = pattern(pathname: "/(\\d+)").pathname.matcher
    assert_respond_to regex, :debug
    assert_respond_to regex.inner, :debug
    [Ecma, Callers].each do |regexp|
      parsed = Pattern.parse(init(pathname: "/(\\d+)"), Options.default, regexp:).pathname.matcher
      [parsed, parsed.inner].each do |value|
        refute_respond_to value, :debug
        refute value.respond_to?("debug")
        error = assert_raises(NoMethodError) { value.debug }
        assert_equal :debug, error.name
        assert_same value, error.receiver
        assert_equal "undefined method 'debug' for an instance of #{value.class}", error.message
      end
    end
  end

  def test_respond_to_answers_for_everything_but_debug_as_ruby_does
    matcher = pattern(pathname: "/(\\d+)").pathname.matcher

    assert_respond_to matcher, :prefix
    assert_respond_to matcher, :debug
    assert matcher.respond_to?("debug")
    refute_respond_to matcher, :no_such_method
    refute_respond_to matcher, :initialize
    assert matcher.respond_to?(:initialize, true)
  end

  WILDCARD = 'Component { pattern_string: "*", regexp: Ok(Regex("^(.*)$")), group_name_list: ["0"], matcher: Matcher { prefix: "", suffix: "", inner: SingleCapture { filter: None, allow_empty: true }, ignore_case: false }, has_regexp_group: false }'
  USER = "Component { pattern_string: \"/users/:id\", regexp: Ok(Regex(\"^/users(?:/([^/]+?))$\")), group_name_list: [\"id\"], matcher: Matcher { prefix: \"/users/\", suffix: \"\", inner: SingleCapture { filter: Some('/'), allow_empty: false }, ignore_case: false }, has_regexp_group: false }"

  def test_a_component_shows_its_fields_and_its_matcher
    parsed = pattern(pathname: "/users/:id")

    assert_equal USER, parsed.pathname.debug
    assert_equal WILDCARD, parsed.protocol.debug
  end

  def test_a_component_with_a_regexp_group_shows_it_inside_its_matcher
    expected = 'Component { pattern_string: "/(\\\\d+)", regexp: Ok(Regex("^(?:/(\\\\d+))$")), group_name_list: ["0"], matcher: Matcher { prefix: "", suffix: "", inner: RegExp { regexp: Ok(Regex("^(?:/(\\\\d+))$")) }, ignore_case: false }, has_regexp_group: true }'

    assert_equal expected, pattern(pathname: "/(\\d+)").pathname.debug
  end

  def test_a_component_built_by_hand_shows_a_regexp_that_failed_to_compile_as_an_error
    inner = Inner::SingleCapture.new(filter: nil, allow_empty: true)
    matcher = Ferro::Urlpattern::Matcher.new(prefix: "p", suffix: "s", inner:, ignore_case: true)
    component = Ferro::Urlpattern::Component.new(pattern_string: "/a", regexp: nil, group_name_list: ["x"], matcher:, has_regexp_group: true)
    expected = 'Component { pattern_string: "/a", regexp: Err(RegExp(())), group_name_list: ["x"], matcher: Matcher { prefix: "p", suffix: "s", inner: SingleCapture { filter: None, allow_empty: true }, ignore_case: true }, has_regexp_group: true }'

    assert_equal expected, component.debug
  end

  def test_a_pattern_shows_each_component_in_the_order_of_the_crates_fields
    fields = Array.new(5, WILDCARD) + [USER] + Array.new(2, WILDCARD)
    names = %w[protocol username password hostname port pathname search hash]

    assert_equal "UrlPattern { #{names.zip(fields).map { |name, text| "#{name}: #{text}" }.join(', ')} }", pattern(pathname: "/users/:id").debug
  end

  def test_a_pattern_made_from_components_shows_what_a_parsed_one_does
    parsed = pattern(pathname: "/users/:id")

    assert_equal parsed.debug, Pattern.new(**parsed.to_h).debug
  end

  def test_a_component_and_a_pattern_of_ecma_regexp_or_a_callers_class_have_no_debug
    assert_respond_to pattern(pathname: "/a").pathname, :debug
    assert_respond_to pattern(pathname: "/a"), :debug
    [Ecma, Callers].each do |regexp|
      parsed = Pattern.parse(init(pathname: "/a"), Options.default, regexp:)
      [parsed, parsed.pathname].each do |value|
        refute_respond_to value, :debug
        error = assert_raises(NoMethodError) { value.debug }
        assert_equal "undefined method 'debug' for an instance of #{value.class}", error.message
      end
    end
  end

  Quirks = Ferro::Urlpattern::Quirks
  QUIRKS_NONE = "protocol: None, username: None, password: None, hostname: None, port: None, pathname: None, search: None, hash: None, base_url: None"

  def test_a_quirks_init_shows_each_field_as_rust_shows_an_option_of_a_string
    given = Quirks::UrlPatternInit.default.with(pathname: '/a"b', base_url: "https://a.example/")
    expected = "UrlPatternInit { #{QUIRKS_NONE.sub('pathname: None', 'pathname: Some("/a\\"b")').sub('base_url: None', 'base_url: Some("https://a.example/")')} }"

    assert_equal "UrlPatternInit { #{QUIRKS_NONE} }", Quirks::UrlPatternInit.default.debug
    assert_equal expected, given.debug
  end

  def test_a_string_or_init_names_its_variant_and_shows_its_field
    assert_equal 'String("a\\"b")', Quirks::StringOrInit::String.new('a"b').debug
    assert_equal "Init(UrlPatternInit { #{QUIRKS_NONE} })", Quirks::StringOrInit::Init.new(Quirks::UrlPatternInit.default).debug
  end

  def test_a_quirks_match_input_shows_its_eight_texts
    blank = 'protocol: "", username: "", password: "", hostname: "", port: "", pathname: "", search: "", hash: ""'

    assert_equal "MatchInput { #{blank} }", Quirks::MatchInput.default.debug
    assert_equal "MatchInput { #{blank.sub('pathname: ""', 'pathname: "/a\\"b"')} }", Quirks::MatchInput.default.with(pathname: '/a"b').debug
  end

  def test_a_match_input_the_crate_parsed_shows_as_the_crate_prints_it
    parsed = Quirks.parse_match_input(url_input("https://a.example/b?c#d"))

    assert_equal 'MatchInput { protocol: "https", username: "", password: "", hostname: "a.example", port: "", pathname: "/b", search: "c", hash: "d" }', parsed.debug
  end

  QUIRKS_WILDCARD = 'UrlPatternComponent { pattern_string: "*", regexp_string: "^(.*)$", matcher: Matcher { prefix: "", suffix: "", inner: SingleCapture { filter: None, allow_empty: true } }, group_name_list: ["0"] }'
  QUIRKS_USER = "UrlPatternComponent { pattern_string: \"/users/:id\", regexp_string: \"^/users(?:/([^/]+?))$\", matcher: Matcher { prefix: \"/users/\", suffix: \"\", inner: SingleCapture { filter: Some('/'), allow_empty: false } }, group_name_list: [\"id\"] }"

  def quirks_pattern(pathname)
    Quirks.parse_pattern(String, init(pathname:), Options.default)
  end

  def test_each_quirks_inner_matcher_shows_its_variant_and_its_fields
    assert_equal 'Literal { literal: "/a" }', quirks_pattern("/a").pathname.matcher.inner.debug
    assert_equal "SingleCapture { filter: Some('/'), allow_empty: false }", quirks_pattern("/users/:id").pathname.matcher.inner.debug
    assert_equal 'RegExp { regexp: "^(?:/(\\\\d+))$" }', quirks_pattern("/(\\d+)").pathname.matcher.inner.debug
    assert_equal "SingleCapture { filter: None, allow_empty: true }", Quirks::InnerMatcher::SingleCapture.new(filter: nil, allow_empty: true).debug
  end

  def test_a_quirks_matcher_shows_its_fields
    expected = "Matcher { prefix: \"/users/\", suffix: \"\", inner: SingleCapture { filter: Some('/'), allow_empty: false } }"

    assert_equal expected, quirks_pattern("/users/:id").pathname.matcher.debug
  end

  def test_a_quirks_component_shows_its_fields_and_its_matcher
    assert_equal QUIRKS_USER, quirks_pattern("/users/:id").pathname.debug
    assert_equal QUIRKS_WILDCARD, quirks_pattern("/users/:id").protocol.debug
  end

  def test_a_quirks_pattern_shows_each_component_and_whether_it_has_a_regexp_group
    fields = Array.new(5, QUIRKS_WILDCARD) + [QUIRKS_USER] + Array.new(2, QUIRKS_WILDCARD)
    names = %w[protocol username password hostname port pathname search hash]
    expected = "UrlPattern { #{names.zip(fields).map { |name, text| "#{name}: #{text}" }.join(', ')}, has_regexp_groups: false }"

    assert_equal expected, quirks_pattern("/users/:id").debug
    assert quirks_pattern("/(\\d+)").debug.end_with?("has_regexp_groups: true }")
  end

  def test_a_quirks_value_has_debug_whatever_regular_expression_type_made_it
    [Ecma, Callers].each do |regexp|
      parsed = Quirks.parse_pattern(regexp, init(pathname: "/users/:id"), Options.default)

      assert_equal QUIRKS_USER, parsed.pathname.debug
      assert_respond_to parsed, :debug
    end
  end
end
