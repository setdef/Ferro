# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"

# The crate's quirks module (urlpattern 0.6.0 src/quirks.rs), but
# EcmaRegexp, which test_regexp.rb covers.
class TestQuirks < Minitest::Test
  include UrlpatternSuite

  Quirks = Ferro::Urlpattern::Quirks
  QuirksInit = Quirks::UrlPatternInit
  StringOrInit = Quirks::StringOrInit
  FIELDS = %i[protocol username password hostname port pathname search hash].freeze
  QInner = Quirks::InnerMatcher
  QMatcher = Quirks::Matcher
  QComponent = Quirks::UrlPatternComponent
  Inner = Ferro::Urlpattern::InnerMatcher

  # A caller's own regular expression class, on Ruby's Regexp.
  class OnRegexp
    def self.syntax
      Ferro::Urlpattern::RegexSyntax::Rust
    end

    def self.parse(pattern, _flags, _force_eval)
      new(pattern)
    end

    attr_reader :pattern_string

    def initialize(pattern)
      @pattern_string = pattern
      @regexp = Regexp.new(pattern)
    end

    def matches(text)
      @regexp.match(text)&.captures
    end
  end

  private def quirks_init(**fields)
    QuirksInit.default.with(**fields)
  end

  private def construct(input, base_url = nil)
    Quirks.process_construct_pattern_input(input, base_url)
  end

  def test_the_quirks_init_defaults_to_all_nil
    assert_equal [nil], QuirksInit.default.to_h.values.uniq
    assert_equal %i[protocol username password hostname port pathname search hash base_url], QuirksInit.members
  end

  def test_the_quirks_init_holds_text_and_its_base_url_as_text
    init = quirks_init(pathname: String.new("/a"), base_url: "https://example.com/")

    assert_equal "/a", init.pathname
    assert_predicate init.pathname, :frozen?
    assert_equal "https://example.com/", init.base_url
    assert_raises(TypeError) { quirks_init(base_url: Ferro::Url::Url.parse("https://example.com/")) }
    assert_raises(TypeError) { quirks_init(port: 80) }
  end

  def test_quirks_inits_are_equal_by_value_and_hash_by_identity
    one = quirks_init(hash: "top")

    assert_equal one, quirks_init(hash: "top")
    refute_equal one, quirks_init(hash: "end")
    refute one.eql?(quirks_init(hash: "top"))
    assert_equal "top", one.to_h.fetch(:hash)
    assert_kind_of Integer, one.hash
  end

  def test_a_string_or_init_is_one_of_two_variants_read_by_position
    text = StringOrInit::String.new(String.new("https://example.com/"))
    init = StringOrInit::Init.new(quirks_init(pathname: "/a"))

    assert_equal ["https://example.com/"], text.to_a
    assert_predicate text.to_a.first, :frozen?
    assert_equal [quirks_init(pathname: "/a")], init.deconstruct
    assert_predicate init, :frozen?
    assert_equal StringOrInit::String.new("https://example.com/"), text
    refute_equal StringOrInit::String.new("/a"), init
    refute text.eql?(StringOrInit::String.new("https://example.com/"))
    case init
    in StringOrInit::Init[Quirks::UrlPatternInit => held] then assert_equal "/a", held.pathname
    end
    assert_raises(TypeError) { StringOrInit::String.new(:a) }
    assert_raises(TypeError) { StringOrInit::Init.new(init(pathname: "/a")) }
  end

  def test_a_constructor_string_becomes_the_crates_init
    init = construct(StringOrInit::String.new("https://example.com/users/:id"))

    assert_instance_of Init, init
    assert_equal Init.parse_constructor_string(String, "https://example.com/users/:id", nil), init
  end

  def test_a_relative_constructor_string_takes_the_base_url_as_text
    init = construct(StringOrInit::String.new("/users/:id"), "https://example.com/app/")

    assert_equal "/users/:id", init.pathname
    assert_equal "https://example.com/app/", init.base_url.to_s
    assert_raises(Error::BaseUrlRequired) { construct(StringOrInit::String.new("/users/:id")) }
  end

  def test_a_base_url_that_is_no_url_raises_the_crates_url_error
    error = assert_raises(Error::Url) { construct(StringOrInit::String.new("/a"), "not a url") }

    assert_instance_of Ferro::Url::ParseError::RelativeUrlWithoutBase, error.to_a.first
    assert_raises(Error::Url) { construct(StringOrInit::Init.new(quirks_init(base_url: "not a url"))) }
  end

  def test_an_init_becomes_the_crates_init_with_its_base_url_parsed
    init = construct(StringOrInit::Init.new(quirks_init(pathname: "b", base_url: "https://example.com/a/")))

    assert_equal init(pathname: "b", base_url: Ferro::Url::Url.parse("https://example.com/a/")), init
  end

  def test_an_init_with_a_separate_base_url_raises_base_url_with_init
    input = StringOrInit::Init.new(quirks_init(pathname: "/a"))

    error = assert_raises(Error::BaseUrlWithInit) { construct(input, "https://example.com/") }
    assert_equal "specifying both an init object, and a separate base URL is not valid", error.message
  end

  def test_a_match_input_defaults_to_empty_text
    assert_equal [""], Quirks::MatchInput.default.to_h.values.uniq
    assert_equal FIELDS, Quirks::MatchInput.members
    assert_raises(TypeError) { Quirks::MatchInput.default.with(port: nil) }
  end

  def test_match_inputs_are_equal_by_value_and_hash_by_identity
    one = Quirks::MatchInput.default.with(hash: "top")

    assert_equal one, Quirks::MatchInput.default.with(hash: "top")
    refute one.eql?(Quirks::MatchInput.default.with(hash: "top"))
    assert_equal "top", one.to_h.fetch(:hash)
  end

  def test_a_url_parses_into_the_eight_texts_the_crate_matches
    input = Quirks.parse_match_input(url_input("https://ann:pw@example.com:8080/a/b?q=1#top"))

    assert_equal ["https", "ann", "pw", "example.com", "8080", "/a/b", "q=1", "top"], input.to_h.values_at(*FIELDS)
    assert_equal "", Quirks.parse_match_input(url_input("https://example.com:443/")).port
  end

  def test_an_init_parses_into_its_canonical_texts
    input = Quirks.parse_match_input(init_input(protocol: "HTTPS", hostname: "Example.COM", pathname: "/a b"))

    assert_equal %w[https example.com /a%20b], input.to_h.values_at(:protocol, :hostname, :pathname)
    assert_equal "", input.search
  end

  def test_an_init_the_crate_cannot_process_parses_into_nil
    assert_nil Quirks.parse_match_input(init_input(protocol: "https", port: "x"))
    assert_raises(TypeError) { Quirks.parse_match_input(init(pathname: "/a")) }
  end

  def test_a_string_is_matched_as_a_url_against_its_base
    input, inputs = Quirks.process_match_input(StringOrInit::String.new("/a"), "https://example.com/b/")

    assert_equal url_input("https://example.com/a"), input
    assert_equal [StringOrInit::String.new("/a"), "https://example.com/b/"], inputs
    refute_predicate inputs, :frozen?
    assert_equal [url_input("https://example.com/a"), [StringOrInit::String.new("https://example.com/a"), nil]],
      Quirks.process_match_input(StringOrInit::String.new("https://example.com/a"), nil)
  end

  def test_a_string_or_base_that_is_no_url_cannot_match
    assert_nil Quirks.process_match_input(StringOrInit::String.new("/a"), nil)
    assert_nil Quirks.process_match_input(StringOrInit::String.new("/a"), "not a url")
  end

  def test_a_dictionary_is_matched_as_an_init_with_its_base_url_parsed
    dictionary = StringOrInit::Init.new(quirks_init(pathname: "/a", base_url: "https://example.com/"))
    input, inputs = Quirks.process_match_input(dictionary, nil)

    assert_equal init_input(pathname: "/a", base_url: Ferro::Url::Url.parse("https://example.com/")), input
    assert_equal [dictionary, nil], inputs
    assert_nil Quirks.process_match_input(StringOrInit::Init.new(quirks_init(base_url: "nope")), nil)
    assert_raises(Error::BaseUrlWithInit) { Quirks.process_match_input(dictionary, "https://example.com/") }
    assert_raises(TypeError) { Quirks.process_match_input("/a", nil) }
  end

  def test_the_quirks_matchers_are_values_with_named_fields
    literal = QInner::Literal.new(literal: "/a")
    single = QInner::SingleCapture.new(filter: "/", allow_empty: false)
    matcher = QMatcher.new(prefix: "/x", suffix: "", inner: single)

    assert_equal({ literal: "/a" }, literal.to_h)
    assert_equal QInner::RegExp.new(regexp: "^a$"), QInner::RegExp.new(regexp: "^a$")
    refute QInner::RegExp.new(regexp: "^a$").eql?(QInner::RegExp.new(regexp: "^a$"))
    assert_equal QMatcher.new(prefix: "/x", suffix: "", inner: single), matcher
    assert_predicate matcher, :frozen?
    case matcher
    in { inner: QInner::SingleCapture(filter:, allow_empty: false) } then assert_equal "/", filter
    end
    assert_raises(TypeError) { QInner::RegExp.new(regexp: nil) }
    assert_raises(ArgumentError) { QInner::SingleCapture.new(filter: "ab", allow_empty: true) }
    assert_raises(TypeError) { QMatcher.new(prefix: "", suffix: "", inner: Ferro::Urlpattern::InnerMatcher::Literal.new(literal: "/")) }
  end

  def test_a_quirks_component_holds_text_and_a_quirks_matcher
    matcher = QMatcher.new(prefix: "", suffix: "", inner: QInner::Literal.new(literal: "/a"))
    component = QComponent.new(pattern_string: "/a", regexp_string: "^/a$", matcher:, group_name_list: [String.new("x")])

    assert_equal ["x"], component.group_name_list
    assert_predicate component.group_name_list, :frozen?
    assert_equal component, QComponent.new(**component.to_h)
    assert_raises(TypeError) { component.with(matcher: pattern(pathname: "/a").pathname.matcher) }
    assert_raises(TypeError) { component.with(group_name_list: [1]) }
  end

  def test_the_inner_matchers_convert_as_the_crate_converts_them
    literal = pattern(pathname: "/foo").pathname.matcher.inner
    single = pattern(pathname: "/foo/:id").pathname.matcher.inner

    assert_equal QInner::Literal.new(literal: "/foo"), QInner.from(literal)
    assert_equal QInner::SingleCapture.new(filter: "/", allow_empty: false), QInner.from(single)
    assert_equal QInner::RegExp.new(regexp: "^a$"), QInner.from(Inner::RegExp.new(regexp: "^a$"))
    assert_equal QInner::RegExp.new(regexp: ""), QInner.from(Inner::RegExp.new(regexp: nil))
    assert_raises(TypeError) { QInner.from(QInner::Literal.new(literal: "/")) }
  end

  def test_a_matcher_converts_without_its_case_flag
    matcher = pattern(Options.default.with(ignore_case: true), pathname: "/foo/:id").pathname.matcher

    assert_equal QMatcher.new(prefix: "/foo/", suffix: "", inner: QInner::SingleCapture.new(filter: "/", allow_empty: false)), QMatcher.from(matcher)
    assert_raises(TypeError) { QMatcher.from(QMatcher.from(matcher)) }
  end

  def test_a_component_converts_its_regexp_to_text_and_an_error_to_empty_text
    component = pattern(pathname: "/users/:id").pathname
    converted = QComponent.from(component)

    assert_equal ["/users/:id", component.regexp, ["id"]], converted.to_h.values_at(:pattern_string, :regexp_string, :group_name_list)
    assert_equal QMatcher.from(component.matcher), converted.matcher
    assert_equal "", QComponent.from(component.with(regexp: nil)).regexp_string
    assert_raises(TypeError) { QComponent.from(converted) }
  end

  def test_the_conversions_take_every_regular_expression_type
    ecma = Pattern.parse(init(pathname: "/(\\d+)"), Options.default, regexp: Quirks::EcmaRegexp).pathname
    caller = Pattern.parse(init(pathname: "/(\\d+)"), Options.default, regexp: OnRegexp).pathname

    assert_equal ecma.regexp.pattern_string, QComponent.from(ecma).regexp_string
    assert_equal QInner::RegExp.new(regexp: ecma.matcher.inner.regexp.pattern_string), QInner.from(ecma.matcher.inner)
    assert_equal "^(?:/(\\d+))$", QComponent.from(caller).regexp_string
    assert_equal "^(?:/(\\d+))$", QMatcher.from(caller.matcher).inner.regexp
    assert_raises(TypeError) { QComponent.from(ecma.with(regexp: "^a$")) }
  end

  def test_an_exception_from_a_callers_pattern_string_propagates
    component = Pattern.parse(init(pathname: "/(\\d+)"), Options.default, regexp: OnRegexp).pathname
    raised = KeyError.new("from pattern_string")
    component.regexp.define_singleton_method(:pattern_string) { raise raised }

    assert_same raised, assert_raises(KeyError) { QComponent.from(component) }
  end

  def test_a_conversion_on_a_subclass_answers_the_subclass
    subclass = Class.new(QComponent)

    matcher_class = Class.new(QMatcher)

    assert_instance_of subclass, subclass.from(pattern(pathname: "/a").pathname)
    assert_instance_of matcher_class, matcher_class.from(pattern(pathname: "/a").pathname.matcher)
  end

  def test_parse_pattern_answers_each_component_as_text
    root = pattern(pathname: "/users/:id/(\\d+)")
    parsed = Quirks.parse_pattern(String, init(pathname: "/users/:id/(\\d+)"), Options.default)

    assert_instance_of Quirks::UrlPattern, parsed
    FIELDS.each { |field| assert_equal QComponent.from(root.to_h.fetch(field)), parsed.to_h.fetch(field), field }
    assert parsed.has_regexp_groups
    refute Quirks.parse_pattern(String, init(pathname: "/a"), Options.default).has_regexp_groups
    assert_equal parsed, Quirks::UrlPattern.new(**parsed.to_h)
    refute parsed.eql?(Quirks::UrlPattern.new(**parsed.to_h))
  end

  def test_parse_pattern_keeps_each_component_in_its_place
    fields = DISTINCT_COMPONENTS
    parsed = Quirks.parse_pattern(String, init(**fields), Options.default)

    assert_equal fields, parsed.to_h.except(:has_regexp_groups).transform_values(&:pattern_string)
  end

  def test_parse_pattern_takes_every_regular_expression_type
    init = init(pathname: "/(\\d+)")
    ecma = Quirks.parse_pattern(Quirks::EcmaRegexp, init, Options.default.with(regex_syntax: Ferro::Urlpattern::RegexSyntax::EcmaScript))
    caller = Quirks.parse_pattern(OnRegexp, init, Options.default)

    assert_equal "^(?:\\/(\\d+))$", ecma.pathname.regexp_string
    assert_equal "^(?:/(\\d+))$", caller.pathname.regexp_string
    assert_raises(TypeError) { Quirks.parse_pattern(Object, init, Options.default) }
  end

  def test_parse_pattern_raises_the_crates_errors
    assert_raises(Error::Parser) { Quirks.parse_pattern(String, init(pathname: "/:a/:a"), Options.default) }
    failing = Class.new(OnRegexp) { define_singleton_method(:parse) { |*| raise Ferro::Urlpattern::Error, "no" } }
    assert_raises(Error::RegExp) { Quirks.parse_pattern(failing, init(pathname: "/(\\d+)"), Options.default) }
    assert_raises(TypeError) { Quirks.parse_pattern(String, quirks_init(pathname: "/a"), Options.default) }
    assert_raises(TypeError) { Quirks.parse_pattern(String, init(pathname: "/a"), nil) }
  end

  def test_the_quirks_pattern_checks_its_fields
    parsed = Quirks.parse_pattern(String, init(pathname: "/a"), Options.default)

    assert_raises(TypeError) { parsed.with(pathname: pattern(pathname: "/a").pathname) }
    assert_raises(TypeError) { parsed.with(has_regexp_groups: nil) }
    assert_equal "/a", parsed.to_h.fetch(:pathname).pattern_string
  end

  def test_parse_pattern_as_lib_answers_the_roots_pattern_of_its_type
    init = init(pathname: "/users/(\\d+)")
    lib = Quirks.parse_pattern_as_lib(String, init, Options.default)
    caller = Quirks.parse_pattern_as_lib(OnRegexp, init, Options.default)
    ecma = Quirks.parse_pattern_as_lib(Quirks::EcmaRegexp, init, Options.default)

    assert_instance_of Pattern, lib
    assert_equal({ "0" => "7" }, lib.exec(init_input(pathname: "/users/7")).pathname.groups)
    assert_instance_of OnRegexp, caller.pathname.regexp
    assert caller.test(init_input(pathname: "/users/7"))
    assert_instance_of Quirks::EcmaRegexp, ecma.pathname.regexp
    assert_raises(Error::Parser) { Quirks.parse_pattern_as_lib(String, init(pathname: "/:a/:a"), Options.default) }
    assert_raises(TypeError) { Quirks.parse_pattern_as_lib(Object, init, Options.default) }
  end

  def test_the_re_exports_name_the_roots_classes
    assert_same Ferro::Urlpattern::Error, Quirks::Error
    assert_same Ferro::Urlpattern::Component, Quirks::Component
  end

  def test_construct_checks_its_arguments
    assert_raises(TypeError) { construct("https://example.com/") }
    assert_raises(TypeError) { construct(StringOrInit::String.new("/a"), Ferro::Url::Url.parse("https://example.com/")) }
  end
end
