# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"

# Matcher#matches, the crate's `Matcher::matches` (urlpattern 0.6.0
# src/matcher.rs:44-95), for each inner matcher and each kind of regular
# expression the gem binds.
class TestMatcherMatches < Minitest::Test
  include UrlpatternSuite

  Matcher = Ferro::Urlpattern::Matcher
  Inner = Ferro::Urlpattern::InnerMatcher
  Ecma = Ferro::Urlpattern::Quirks::EcmaRegexp

  # A regular expression of the caller's, on Ruby's own Regexp, that
  # records the text it is asked to match.
  class Onig
    class << self
      attr_accessor :asked
    end

    attr_reader :pattern_string

    def initialize(pattern)
      @pattern_string = pattern
      @regexp = Regexp.new(pattern)
    end

    def matches(text)
      (self.class.asked ||= []) << text
      @regexp.match(text)&.captures
    end
  end

  def setup
    Onig.asked = []
  end

  def matcher(inner, prefix: "", suffix: "", ignore_case: false)
    Matcher.new(prefix:, suffix:, inner:, ignore_case:)
  end

  def literal(text, **)
    matcher(Inner::Literal.new(literal: text), **)
  end

  def single(filter: nil, allow_empty: true, **)
    matcher(Inner::SingleCapture.new(filter:, allow_empty:), **)
  end

  def regexp(value, **)
    matcher(Inner::RegExp.new(regexp: value), **)
  end

  def test_a_literal_captures_nothing
    assert_equal [], literal("/foo").matches("/foo")
    assert_nil literal("/foo").matches("/fo")
    assert_nil literal("/foo").matches("/FOO")
  end

  def test_the_prefix_and_the_suffix_are_cut_off_before_the_inner_matcher_sees_the_input
    matcher = literal("mid", prefix: "/a", suffix: "/z")

    assert_equal [], matcher.matches("/amid/z")
    assert_nil matcher.matches("/amid/y")
    assert_nil matcher.matches("/bmid/z")
    assert_nil matcher.matches("/a/z")
    assert_equal ["x"], single(prefix: "/a", suffix: "/z").matches("/ax/z")
  end

  def test_an_input_shorter_than_the_prefix_and_the_suffix_together_does_not_match
    # "abc" starts with "ab" and ends with "bc", but the two overlap.
    assert_nil single(prefix: "ab", suffix: "bc").matches("abc")
    assert_equal [""], single(prefix: "ab", suffix: "bc").matches("abbc")
  end

  def test_ignore_case_compares_a_literal_without_regard_to_case_but_not_the_prefix
    assert_equal [], literal("Users", prefix: "/", ignore_case: true).matches("/uSERS")
    assert_nil literal("Users", prefix: "/", ignore_case: false).matches("/uSERS")
    assert_nil literal("Users", prefix: "/A", ignore_case: true).matches("/auSERS")
    assert_equal [], literal("École", ignore_case: true).matches("éCOLE")
  end

  def test_a_single_capture_captures_the_text_that_remains
    assert_equal ["ann"], single(prefix: "/users/").matches("/users/ann")
    assert_equal ["a/b"], single.matches("a/b")
  end

  def test_a_single_capture_refuses_its_filter_character
    assert_equal ["ab"], single(filter: "/").matches("ab")
    assert_nil single(filter: "/").matches("a/b")
  end

  def test_a_single_capture_allows_an_empty_text_only_when_it_says_so
    assert_equal [""], single(allow_empty: true).matches("")
    assert_nil single(allow_empty: false).matches("")
    assert_nil single(allow_empty: false, prefix: "/a").matches("/a")
  end

  def test_ignore_case_makes_a_single_capture_refuse_its_filter_in_either_case
    assert_nil single(filter: "A", ignore_case: true).matches("bab")
    assert_equal ["bab"], single(filter: "A", ignore_case: false).matches("bab")
    assert_nil single(filter: "a", ignore_case: true).matches("bAb")
  end

  def test_a_regular_expression_captures_its_groups_without_the_whole_match
    matcher = regexp("^(\\d+)-(\\w+)$")

    assert_equal %w[12 ab], matcher.matches("12-ab")
    assert_nil matcher.matches("12-")
  end

  def test_a_group_that_took_no_part_is_nil
    assert_equal [nil, "b"], regexp("^(a)?(b)$").matches("b")
  end

  def test_a_regular_expression_sees_the_text_that_remains
    assert_equal ["1"], regexp("^(\\d)$", prefix: "/n/").matches("/n/1")
    assert_nil regexp("^(\\d)$", prefix: "/n/").matches("/n/x")
  end

  def test_a_regular_expression_that_failed_to_compile_never_matches
    assert_nil regexp(nil).matches("a")
    assert_nil regexp(nil, prefix: "/").matches("/a")
  end

  def test_a_string_the_regex_crate_refuses_raises_argument_error
    assert_raises(ArgumentError) { regexp("(").matches("a") }
  end

  def test_an_ecmascript_regular_expression_matches_as_its_own_method_does
    ecma = Ecma.parse("^(a)(b)?$", "u", false)
    matcher = regexp(ecma)

    assert_equal ["a", nil], matcher.matches("a")
    assert_equal ["a", ecma.matches("ab").last], matcher.matches("ab")
    assert_nil matcher.matches("c")
  end

  def test_a_regular_expression_of_the_callers_class_matches_the_remaining_text
    matcher = regexp(Onig.new("^(\\d+)$"), prefix: "/n/")

    assert_equal ["12"], matcher.matches("/n/12")
    assert_nil matcher.matches("/n/x")
    assert_equal %w[12 x], Onig.asked
  end

  def test_what_the_callers_matches_raises_propagates
    raised = KeyError.new("from matches")
    raising = Class.new(Onig) { define_method(:matches) { |_text| raise raised } }
    throwing = Class.new(Onig) { define_method(:matches) { |_text| throw :done, :thrown } }

    assert_same raised, assert_raises(KeyError) { regexp(raising.new("a")).matches("a") }
    assert_equal :thrown, catch(:done) { regexp(throwing.new("a")).matches("a") }
  end

  def test_a_capture_the_caller_answers_need_not_be_part_of_the_text
    elsewhere = Class.new(Onig) { define_method(:matches) { |_text| [String.new("not in the text")] } }
    matcher = regexp(elsewhere.new("a"))

    assert_equal [["not in the text"]] * 3, 3.times.map { matcher.matches("a") }
  end

  def test_the_callers_object_survives_garbage_collection
    matcher = regexp(Onig.new("^(\\d+)$"))
    GC.verify_compaction_references(expand_heap: true, toward: :empty) if GC.respond_to?(:verify_compaction_references)
    GC.stress = true
    begin
      found = matcher.matches("42")
    ensure
      GC.stress = false
    end

    assert_equal ["42"], found
  end

  def test_the_matchers_of_a_pattern_answer_what_exec_answers
    pattern = pattern(pathname: "/foo/:id/(\\d+)")
    component = pattern.pathname

    assert_equal %w[bar 7], component.matcher.matches("/foo/bar/7")
    assert_equal pattern.exec(init_input(pathname: "/foo/bar/7")).pathname.groups.values, component.matcher.matches("/foo/bar/7")
    assert_equal ["bar"], pattern(pathname: "/foo/:id").pathname.matcher.matches("/foo/bar")
  end

  def test_an_input_that_is_not_a_string_raises_type_error
    assert_raises(TypeError) { literal("a").matches(nil) }
    assert_raises(TypeError) { literal("a").matches(:a) }
  end
end
