# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"

# The values of the gem's public fields: RegexSyntax, UrlPatternOptions,
# UrlPatternInit, UrlPatternMatchInput, Component, Matcher, and
# InnerMatcher.
class TestValues < Minitest::Test
  include UrlpatternSuite

  Syntax = Ferro::Urlpattern::RegexSyntax
  Matcher = Ferro::Urlpattern::Matcher
  Inner = Ferro::Urlpattern::InnerMatcher

  def test_regex_syntax_has_the_crates_two_values_and_default
    assert_same Syntax::Rust, Syntax.default
    assert_equal "Rust", Syntax::Rust.debug
    assert_equal "EcmaScript", Syntax::EcmaScript.debug
    assert_predicate Syntax::Rust, :frozen?
    assert_raises(NoMethodError) { Syntax.new(:Other) }
  end

  # The crate derives Copy on RegexSyntax (urlpattern 0.6.0
  # src/parser.rs:15-17), so in Rust a copy is the value itself
  # (docs/contributors/design/translation.md, the `Copy` row).
  def test_a_copy_of_a_regex_syntax_is_the_value
    [Syntax::Rust, Syntax::EcmaScript].each do |value|
      assert_same value, value.dup
      assert_same value, value.clone
      assert_same value, value.clone(freeze: true)
      assert_same value, value.clone(freeze: nil)
      error = assert_raises(ArgumentError) { value.clone(freeze: false) }
      assert_equal "can't unfreeze #{value.class}", error.message
    end
  end

  def test_a_marshal_copy_of_a_regex_syntax_is_the_constant
    [Syntax::Rust, Syntax::EcmaScript].each do |value|
      assert_same value, Marshal.load(Marshal.dump(value))
    end
    error = assert_raises(ArgumentError) { Syntax._load("Other") }
    assert_equal "no RegexSyntax variant Other", error.message
  end

  def test_options_default_and_change
    options = Options.default

    assert_same Syntax::Rust, options.regex_syntax
    refute options.ignore_case
    assert_equal Options.new(regex_syntax: Syntax::Rust, ignore_case: true), options.with(ignore_case: true)
    assert_raises(TypeError) { options.with(ignore_case: 1) }
    assert_raises(TypeError) { options.with(regex_syntax: :Rust) }
    assert_equal 1, { options => 1 }[options]
  end

  def test_the_ecmascript_syntax_writes_slashes_escaped
    options = Options.default.with(regex_syntax: Syntax::EcmaScript)
    component = pattern(options, pathname: "/a/b").pathname

    assert_equal "^\\/a\\/b$", component.to_h.fetch(:regexp) if component.matcher.inner.is_a?(Inner::RegExp)
    assert_equal "/a/b", component.pattern_string
  end

  def test_init_default_is_all_nil
    assert_equal [nil], Init.default.to_h.values.uniq
  end

  def test_init_keeps_text_frozen_and_checks_each_field
    init = Init.default.with(pathname: String.new("/a"))

    assert_predicate init.pathname, :frozen?
    assert_equal "/a", init.pathname
    assert_raises(ArgumentError) { Init.new(pathname: "/a") }
  end

  def test_the_init_of_a_constructor_string_is_the_crates
    init = Init.parse_constructor_string(String, "https://example.com:8080/a/b?q=1#top", nil)

    assert_equal ["https", nil, nil, "example.com", "8080", "/a/b", "q=1", "top"], init.to_h.values_at(:protocol, :username, :password, :hostname, :port, :pathname, :search, :hash)
  end

  def test_a_relative_constructor_string_takes_its_base_url
    base = Ferro::Url::Url.parse("https://example.com/a/")
    init = Init.parse_constructor_string(String, "b", base)

    assert_equal "b", init.pathname
    assert_equal base.to_s, init.base_url.to_s
    assert_equal "/a/b", Pattern.pathname(Pattern.parse(init, Options.default))
  end

  def test_a_match_input_reads_by_position_and_compares_by_value
    init = init(pathname: "/a")
    input = Input::Init.new(init)

    assert_equal [init], input.deconstruct
    assert_equal [init], input.to_a
    assert_equal Input::Init.new(init), input
    refute_equal Input::Init.new(init(pathname: "/b")), input
    refute_equal Input::Url.new(Ferro::Url::Url.parse("https://example.com/")), input
    assert_predicate input, :frozen?
    case input
    in Input::Init[matched] then assert_same init, matched
    end
  end

  def test_matcher_and_its_variants_are_values_with_named_fields
    inner = Inner::SingleCapture.new(filter: "/", allow_empty: false)
    matcher = Matcher.new(prefix: "/a", suffix: "", inner:, ignore_case: false)

    assert_equal({ filter: "/", allow_empty: false }, inner.to_h)
    assert_same inner, matcher.inner
    assert_equal "/a", matcher.prefix
    case inner
    in Inner::SingleCapture(filter:, allow_empty:) then assert_equal ["/", false], [filter, allow_empty]
    end
    assert_raises(TypeError) { Matcher.new(prefix: "", suffix: "", inner: "x", ignore_case: false) }
    assert_raises(ArgumentError) { Inner::SingleCapture.new(filter: "ab", allow_empty: true) }
    assert_equal "/x", Inner::Literal.new(literal: "/x").literal
    assert_equal "^a$", Inner::RegExp.new(regexp: "^a$").regexp
    assert_raises(Error::RegExp) { Inner::RegExp.new(regexp: nil).regexp }
  end

  def test_the_crates_matchers_by_component
    literal = pattern(pathname: "/foo").pathname.matcher
    single = pattern(pathname: "/foo/:id").pathname.matcher
    regexp = pattern(pathname: "/foo/:id?").pathname.matcher

    assert_instance_of Inner::Literal, literal.inner
    assert_equal "/foo", literal.inner.literal
    assert_instance_of Inner::SingleCapture, single.inner
    assert_equal ["/foo/", "/"], [single.prefix, single.inner.filter]
    assert_instance_of Inner::RegExp, regexp.inner
  end

  def test_components_and_matchers_are_equal_only_to_themselves
    one = pattern(pathname: "/a").pathname
    other = pattern(pathname: "/a").pathname

    refute_equal one, other
    assert_equal one, one
    refute_equal one.matcher, other.matcher
    refute_equal one.matcher.inner, other.matcher.inner
  end

  def test_results_are_equal_by_value
    first = pattern(pathname: "/a").exec(init_input(pathname: "/a"))
    second = pattern(pathname: "/a").exec(init_input(pathname: "/a"))

    assert_equal first, second
    assert_equal first.pathname, second.pathname
    assert_predicate first.pathname.groups, :frozen?
    assert_raises(TypeError) { first.with(port: 1) }
  end
end
