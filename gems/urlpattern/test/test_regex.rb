# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"

using Ferro::Urlpattern::RegExp

# The crate's implementation of its RegExp trait for regex's Regex
# (urlpattern 0.6.0 src/regexp.rs:23-47), which a String stands for, as a
# refinement of String that brings the trait's four methods into scope.
class TestRegex < Minitest::Test
  include UrlpatternSuite

  def test_string_answers_the_syntax_of_regex
    assert_same Ferro::Urlpattern::RegexSyntax::Rust, String.syntax
  end

  def test_string_parse_answers_the_pattern_of_the_regex_it_compiles
    regexp = String.parse("^a(b)?$", "u", false)

    assert_equal "^a(b)?$", regexp
    assert_instance_of String, regexp
    refute_predicate regexp, :frozen?
    # The crate's impl ignores the flags and force_eval.
    assert_equal "^a$", String.parse("^a$", "ui", true)
  end

  def test_string_parse_raises_the_crates_err
    error = assert_raises(Error) { String.parse("(", "u", false) }

    assert_instance_of Error, error
    assert_equal "<regex::Regex as urlpattern::regexp::RegExp>::parse returned Err(())", error.message
  end

  def test_string_parse_answers_an_instance_of_its_receiver
    subclass = Class.new(String)

    assert_instance_of subclass, subclass.parse("^a$", "u", false)
  end

  def test_a_string_matches_as_the_regex_it_stands_for
    assert_equal ["b", nil], "^a(b)(c)?$".matches("ab")
    assert_equal %w[b c], "^a(b)(c)?$".matches("abc")
    assert_equal [], "^a$".matches("a")
    assert_nil "^a(b)?$".matches("x")
  end

  def test_a_string_answers_its_pattern_string
    regexp = "^a(b)?$"

    assert_equal regexp, regexp.pattern_string
    refute_same regexp, regexp.pattern_string
  end

  def test_a_components_regexp_answers_the_traits_methods
    regexp = pattern(pathname: "/users/(\\d+)").pathname.regexp

    assert_equal ["7"], regexp.matches("/users/7")
    assert_nil regexp.matches("/users/x")
    assert_equal regexp, regexp.pattern_string
  end

  def test_a_string_that_is_no_regex_raises_argument_error
    assert_raises(ArgumentError) { "(".matches("(") }
    assert_raises(ArgumentError) { "(".pattern_string }
  end

  def test_the_methods_check_their_arguments
    assert_raises(TypeError) { String.parse(1, "u", false) }
    assert_raises(TypeError) { String.parse("a", nil, false) }
    assert_raises(TypeError) { String.parse("a", "u", nil) }
    assert_raises(TypeError) { "a".matches(1) }
  end

  # A caller's class that delegates to String.parse passes its Error back to
  # the crate as Err(()), as translation.md's row for the trait has it.
  class Delegating
    def self.syntax
      String.syntax
    end

    def self.parse(pattern, flags, force_eval)
      new(String.parse(pattern, flags, force_eval))
    end

    attr_reader :pattern_string

    def initialize(pattern_string)
      @pattern_string = pattern_string
    end

    def matches(text)
      pattern_string.matches(text)
    end
  end

  def test_a_class_that_delegates_to_string_works_as_a_pattern_type
    found = Pattern.parse(init(pathname: "/users/(\\d+)"), Options.default, regexp: Delegating)

    assert_equal({ "0" => "7" }, found.exec(url_input("https://example.com/users/7")).pathname.groups)
    assert_raises(Error::RegExp) { Pattern.parse(init(pathname: "/(a(?=b))"), Options.default, regexp: Delegating) }
  end

  def test_the_refinement_changes_string_only_where_it_is_used
    refute TOPLEVEL_BINDING.eval('"".respond_to?(:matches)')
    refute TOPLEVEL_BINDING.eval("String.respond_to?(:parse)")
  end
end
