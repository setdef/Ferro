# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"

# A caller's own class as the crate's R, the RegExp trait a caller implements
# (urlpattern 0.6.0 src/regexp.rs:3-21), as translation.md's row for such a
# trait has it.
class TestCallerRegExp < Minitest::Test
  include UrlpatternSuite

  Syntax = Ferro::Urlpattern::RegexSyntax

  # A RegExp of the caller's, on Ruby's own Regexp, that records what the
  # crate asks of it.
  class Onig
    class << self
      attr_accessor :calls, :answer_syntax

      def syntax
        (self.calls ||= []) << [:syntax]
        answer_syntax || Syntax::Rust
      end

      def parse(pattern, flags, force_eval)
        (self.calls ||= []) << [:parse, pattern, flags, force_eval]
        new(pattern, flags)
      rescue RegexpError
        raise Ferro::Urlpattern::Error, "no"
      end
    end

    attr_reader :pattern_string

    def initialize(pattern, flags)
      @pattern_string = pattern
      @regexp = Regexp.new(pattern, flags.include?("i") ? Regexp::IGNORECASE : nil)
    end

    def matches(text)
      @regexp.match(text)&.captures
    end
  end

  def setup
    Onig.calls = []
    Onig.answer_syntax = nil
  end

  def onig_pattern(regexp = Onig, options = Options.default, **fields)
    Pattern.parse(init(**fields), options, regexp:)
  end

  def test_a_pattern_compiles_and_matches_with_the_callers_class
    pattern = onig_pattern(pathname: "/users/:id/(\\d+)")

    assert_instance_of Onig, pattern.pathname.regexp
    assert_instance_of Onig, pattern.pathname.matcher.inner.regexp
    assert_equal({ "id" => "ann", "0" => "7" }, pattern.exec(init_input(pathname: "/users/ann/7")).pathname.groups)
    refute pattern.test(init_input(pathname: "/users/ann/x"))
  end

  def test_the_crate_asks_the_class_for_its_syntax_and_to_parse
    onig_pattern(pathname: "/a/(\\d+)")

    assert_includes Onig.calls, [:syntax]
    assert_includes Onig.calls, [:parse, "^/a(?:/(\\d+))$", "u", false]
  end

  def test_an_ecmascript_class_is_parsed_again_with_force_eval
    # The crate parses a pattern with a regexp group again, forced, when R's
    # syntax is EcmaScript (src/component.rs:47-53).
    Onig.answer_syntax = Syntax::EcmaScript
    onig_pattern(pathname: "/a/(\\d+)")

    assert_includes Onig.calls, [:parse, "^/a(?:/(\\d+))$", "u", true]
  end

  def test_the_gems_error_from_parse_is_the_crates_err
    assert_raises(Error::RegExp) { onig_pattern(pathname: "/a/(\\p{Nope})") }

    subclass = Class.new(Onig) do
      def self.parse(*)
        raise Ferro::Urlpattern::Error::Parser, { DuplicateName: "x" }
      end
    end
    assert_raises(Error::RegExp) { onig_pattern(subclass, pathname: "/a/(\\d+)") }
  end

  def test_any_other_exception_from_parse_propagates_as_itself
    raised = ArgumentError.new("the caller's own")
    failing = Class.new(Onig) { define_singleton_method(:parse) { |*| raise raised } }

    assert_same raised, assert_raises(ArgumentError) { onig_pattern(failing, pathname: "/a/(\\d+)") }
  end

  def test_an_exception_or_a_throw_from_matches_propagates
    raising = onig_pattern(pathname: "/a/(\\d+)")
    raised = KeyError.new("from matches")
    raising.pathname.matcher.inner.regexp.define_singleton_method(:matches) { |_text| raise raised }
    throwing = onig_pattern(pathname: "/a/(\\d+)")
    throwing.pathname.matcher.inner.regexp.define_singleton_method(:matches) { |_text| throw :done, :thrown }

    assert_same raised, assert_raises(KeyError) { raising.exec(init_input(pathname: "/a/1")) }
    assert_equal :thrown, catch(:done) { throwing.exec(init_input(pathname: "/a/1")) }
  end

  def test_a_capture_need_not_be_part_of_the_text
    # The crate borrows each capture for the length of its call; the gem
    # lends a copy of what the caller's matches answered.
    pattern = onig_pattern(pathname: "/a/(\\d+)")
    pattern.pathname.matcher.inner.regexp.define_singleton_method(:matches) { |_text| ["not in the text"] }

    groups = 3.times.map { pattern.exec(init_input(pathname: "/a/1")).pathname.groups }

    assert_equal [{ "0" => "not in the text" }] * 3, groups
  end

  def test_answers_of_the_wrong_type_raise_type_error
    pattern = onig_pattern(pathname: "/a/(\\d+)")
    pattern.pathname.matcher.inner.regexp.define_singleton_method(:matches) { |_text| :nope }

    assert_raises(TypeError) { pattern.exec(init_input(pathname: "/a/1")) }
    Onig.answer_syntax = :Rust
    assert_raises(TypeError) { onig_pattern(pathname: "/a/(\\d+)") }
  end

  def test_a_class_must_answer_the_traits_class_methods
    assert_raises(TypeError) { onig_pattern(Object, pathname: "/a") }
    assert_raises(TypeError) { Init.parse_constructor_string(Object, "https://example.com/", nil) }
  end

  def test_a_constructor_string_takes_the_callers_class
    init = Init.parse_constructor_string(Onig, "https://example.com/users/:id", nil)

    assert_equal "/users/:id", init.pathname
    assert_includes Onig.calls.map(&:first), :parse
  end

  def test_a_pattern_built_from_the_callers_components_matches_with_them
    source = onig_pattern(pathname: "/users/(\\d+)")
    built = Pattern.new(**source.to_h)

    assert_same source.pathname.regexp, built.pathname.regexp
    assert built.test(init_input(pathname: "/users/7"))
    assert_raises(TypeError) { source.with(search: pattern(search: "q").search) }
    assert_raises(TypeError) { source.with(search: onig_pattern(Class.new(Onig), search: "q").search) }
  end

  def test_a_call_inside_a_callback_keeps_each_calls_class
    inner = Class.new(Onig)
    outer = Class.new(Onig) do
      define_singleton_method(:parse) do |pattern, flags, force_eval|
        Pattern.parse(Init.default.with(pathname: "/(\\d+)"), Options.default, regexp: inner)
        super(pattern, flags, force_eval)
      end
    end

    pattern = onig_pattern(outer, pathname: "/a/(\\d+)")

    assert_instance_of outer, pattern.pathname.regexp
    assert_instance_of inner, Pattern.parse(init(pathname: "/(\\d+)"), Options.default, regexp: inner).pathname.regexp
  end

  def test_the_callers_objects_survive_garbage_collection
    # Only the parse runs under stress: it is the call that hands the crate
    # the caller's objects, and under stress every allocation is a full
    # collection, so building the init inside would double the test's cost
    # (setdef/Ferro#430).
    source = init(pathname: "/users/:id/(\\d+)")
    pattern = nil
    GC.stress = true
    begin
      pattern = Pattern.parse(source, Options.default, regexp: Onig)
    ensure
      GC.stress = false
    end
    # Moves every object compaction can move, so a pattern that did not pin
    # the caller's objects would call a moved one.
    GC.verify_compaction_references(expand_heap: true, toward: :empty) if GC.respond_to?(:verify_compaction_references)

    assert_equal({ "id" => "b", "0" => "2" }, pattern.exec(init_input(pathname: "/users/b/2")).pathname.groups)
  end
end
