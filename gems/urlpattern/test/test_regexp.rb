# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"

# The regular expression types a pattern compiles with: regex's Regex, which
# a String stands for and which is the default, and the crate's
# quirks::EcmaRegexp, with the regexp: keyword and the leading class argument
# that choose one (urlpattern 0.6.0 src/regexp.rs, src/quirks.rs:178-205).
class TestRegExp < Minitest::Test
  include UrlpatternSuite

  Ecma = Ferro::Urlpattern::Quirks::EcmaRegexp
  Inner = Ferro::Urlpattern::InnerMatcher

  def test_ecma_regexp_answers_the_crates_syntax
    assert_same Ferro::Urlpattern::RegexSyntax::EcmaScript, Ecma.syntax
  end

  def test_ecma_regexp_keeps_its_pattern_and_matches_with_it
    regexp = Ecma.parse("^a(b)(c)?$", "u", false)

    assert_equal "^a(b)(c)?$", regexp.pattern_string
    assert_equal ["b", nil], regexp.matches("ab")
    assert_equal %w[b c], regexp.matches("abc")
    assert_nil regexp.matches("x")
  end

  # The crate keeps the flags and compiles with regex's Regex, which ignores
  # them (urlpattern 0.6.0 src/quirks.rs:197-199, src/regexp.rs:28-30), and
  # no other method reads them. So "i" does not ignore case here either.
  def test_ecma_regexp_flags_change_nothing
    regexp = Ecma.parse("^a$", "ui", false)

    assert_equal [], regexp.matches("a")
    assert_nil regexp.matches("A")
  end

  def test_ecma_regexp_checks_its_pattern_only_when_told_to
    unchecked = Ecma.parse("(", "u", false)

    assert_equal "(", unchecked.pattern_string
    assert_nil unchecked.matches("(")
    error = assert_raises(Error) { Ecma.parse("(", "u", true) }
    assert_instance_of Error, error
    assert_equal "urlpattern::quirks::EcmaRegexp::parse returned Err(())", error.message
  end

  def test_ecma_regexp_has_no_constructor_and_no_copy
    regexp = Ecma.parse("^a$", "u", false)

    assert_raises(NoMethodError) { Ecma.new }
    assert_raises(TypeError) { regexp.dup }
    assert_raises(TypeError) { regexp.clone }
    refute_equal Ecma.parse("^a$", "u", false), regexp
    assert_predicate regexp, :frozen?
  end

  def test_ecma_regexp_parse_answers_an_instance_of_its_receiver
    subclass = Class.new(Ecma)

    assert_instance_of subclass, subclass.parse("^a$", "u", false)
  end

  def test_ecma_regexp_checks_its_arguments
    assert_raises(TypeError) { Ecma.parse(1, "u", false) }
    assert_raises(TypeError) { Ecma.parse("a", "u", nil) }
    assert_raises(TypeError) { Ecma.parse("a", "u", false).matches(1) }
  end

  def test_a_pattern_compiles_with_regex_by_default
    assert_instance_of String, pattern(pathname: "/(\\d+)").pathname.regexp
    assert_instance_of String, Pattern.parse(init(pathname: "/(\\d+)"), Options.default, regexp: String).pathname.regexp
  end

  def test_a_pattern_compiles_with_ecma_regexp_when_told_to
    pattern = Pattern.parse(init(pathname: "/users/(\\d+)/:name"), Options.default, regexp: Ecma)
    default = pattern(pathname: "/users/(\\d+)/:name")

    assert_instance_of Ecma, pattern.pathname.regexp
    assert_equal default.pathname.regexp, pattern.pathname.regexp.pattern_string
    assert_instance_of Ecma, pattern.pathname.matcher.inner.regexp
    assert_equal({ "0" => "7", "name" => "ann" }, pattern.exec(url_input("https://example.com/users/7/ann")).pathname.groups)
    refute pattern.test(url_input("https://example.com/users/x/ann"))
  end

  def test_an_ecma_regexp_pattern_checks_a_regexp_group_with_regex
    # The crate parses a pattern with a regexp group again, checked, when
    # R's syntax is EcmaScript (src/component.rs:47-53).
    assert_raises(Error::RegExp) { Pattern.parse(init(pathname: "/(a(?=b))"), Options.default, regexp: Ecma) }
  end

  def test_a_pattern_refuses_a_class_that_does_not_answer_the_trait
    assert_raises(TypeError) { Pattern.parse(init(pathname: "/a"), Options.default, regexp: Object) }
    assert_raises(TypeError) { Pattern.parse(init(pathname: "/a"), Options.default, regexp: Class.new(String)) }
  end

  def test_a_pattern_built_from_components_takes_their_regexp_class
    source = Pattern.parse(init(pathname: "/users/(\\d+)"), Options.default, regexp: Ecma)
    built = Pattern.new(**source.to_h)

    assert_instance_of Ecma, built.pathname.regexp
    assert built.test(init_input(pathname: "/users/7"))
    refute built.test(init_input(pathname: "/users/x"))
    assert_raises(ArgumentError) { Pattern.new(**source.to_h, regexp: Ecma) }
  end

  def test_with_keeps_the_regexp_class_and_refuses_another
    source = Pattern.parse(init(pathname: "/users/(\\d+)"), Options.default, regexp: Ecma)
    changed = source.with(search: Pattern.parse(init(search: "q"), Options.default, regexp: Ecma).search)

    assert_instance_of Ecma, changed.pathname.regexp
    assert changed.test(init_input(pathname: "/users/7", search: "q"))
    assert_raises(TypeError) { source.with(search: pattern(search: "q").search) }
    assert_raises(TypeError) { pattern(pathname: "/users/(\\d+)").with(search: changed.search) }
  end

  def test_a_component_and_an_inner_matcher_hold_an_ecma_regexp
    regexp = Ecma.parse("^a$", "u", false)

    assert_same regexp, Inner::RegExp.new(regexp:).regexp
    component = Ferro::Urlpattern::Component.new(pattern_string: "a", regexp:, group_name_list: [],
      matcher: pattern(pathname: "a").pathname.matcher, has_regexp_group: false)
    assert_same regexp, component.regexp
  end

  def test_a_constructor_string_takes_its_regexp_class_first
    assert_equal "/users/:id", Init.parse_constructor_string(String, "https://example.com/users/:id", nil).pathname
    assert_equal "/users/:id", Init.parse_constructor_string(Ecma, "https://example.com/users/:id", nil).pathname
    assert_raises(TypeError) { Init.parse_constructor_string(Object, "https://example.com/", nil) }
    assert_raises(ArgumentError) { Init.parse_constructor_string(String, "https://example.com/") }
  end
end
