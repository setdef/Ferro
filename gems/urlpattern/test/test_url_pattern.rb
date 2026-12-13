# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"

# UrlPattern, its parse, its matching, and the class methods of the crate's
# names. The crate's own tests of these (issue26, issue46, has_regexp_group,
# issue54) are ported from urlpattern 0.6.0 src/lib.rs:1045-1120.
class TestUrlPattern < Minitest::Test
  include UrlpatternSuite

  def test_a_pattern_matches_a_url_and_answers_its_groups
    pattern = pattern(pathname: "/users/:id")
    result = pattern.exec(url_input("https://example.com/users/123"))

    assert_equal({ "id" => "123" }, result.pathname.groups)
    assert_equal "/users/123", result.pathname.input
    assert pattern.test(url_input("https://example.com/users/123"))
    refute pattern.test(url_input("https://example.com/other"))
    assert_nil pattern.exec(url_input("https://example.com/other"))
  end

  def test_a_pattern_matches_an_init
    pattern = pattern(pathname: "/users/:id")

    assert_equal "7", pattern.exec(init_input(pathname: "/users/7")).pathname.groups["id"]
  end

  def test_each_component_of_a_result_is_the_one_the_crate_matched
    init = DISTINCT_COMPONENTS
    result = pattern(**init).exec(Input::Init.new(self.init(**init)))

    assert_equal init, result.to_h.transform_values(&:input)
  end

  def test_an_optional_group_that_did_not_match_is_nil
    result = pattern(pathname: "/a/:b?").exec(init_input(pathname: "/a"))

    assert_equal({ "b" => nil }, result.pathname.groups)
  end

  def test_groups_follow_the_order_of_the_group_name_list
    pattern = pattern(pathname: "/:z/:a/:m")
    groups = pattern.exec(init_input(pathname: "/1/2/3")).pathname.groups

    assert_equal pattern.pathname.group_name_list, groups.keys
  end

  # The crate zips the component's names with the captures, so a name that
  # has no capture has no key (src/component.rs:79-91).
  def test_a_name_without_a_capture_has_no_key_in_the_groups
    literal = pattern(pathname: "/a")
    named = literal.with(pathname: literal.pathname.with(group_name_list: ["id"]))
    captured = pattern(pathname: "/:a")
    extra = captured.with(pathname: captured.pathname.with(group_name_list: %w[a b]))

    assert_empty named.exec(init_input(pathname: "/a")).pathname.groups
    assert_equal({ "a" => "x" }, extra.exec(init_input(pathname: "/x")).pathname.groups)
  end

  def test_issue26_a_trailing_dot_after_a_name_parses
    assert_equal "/:foo.", Pattern.pathname(pattern(pathname: "/:foo."))
  end

  def test_issue46_a_constructor_string_with_a_non_ascii_name_parses
    Init.parse_constructor_string(String, ":café://:foo", nil)
  end

  def test_has_regexp_groups
    refute pattern(pathname: "/:foo.").has_regexp_groups
    assert pattern(pathname: "/(.*?)").has_regexp_groups
  end

  def test_issue54_a_name_with_a_middle_dot_parses
    pattern(pathname: "/:thereisa\u{30FB}middledot.")
  end

  def test_ignore_case_matches_in_any_case
    options = Options.default.with(ignore_case: true)

    assert pattern(options, pathname: "/users").test(url_input("https://example.com/USERS"))
    refute pattern(pathname: "/users").test(url_input("https://example.com/USERS"))
  end

  def test_the_crates_method_is_a_class_method_that_takes_the_pattern
    pattern = pattern(pathname: "/a/:b")

    assert_equal "/a/:b", Pattern.pathname(pattern)
    assert_equal "*", Pattern.protocol(pattern)
    assert_instance_of Ferro::Urlpattern::Component, pattern.pathname
    assert_raises(ArgumentError) { Pattern.pathname }
    assert_raises(ArgumentError) { Pattern.pathname(pattern, pattern) }
  end

  def test_the_hash_field_is_a_member_and_ruby_keeps_hash
    pattern = pattern(hash: "top")

    assert_equal "top", Pattern.hash(pattern)
    assert_equal "top", pattern.to_h.fetch(:hash).pattern_string
    assert_kind_of Integer, pattern.hash
    assert_kind_of Integer, Pattern.hash
  end

  def test_a_pattern_and_its_class_work_as_hash_keys
    pattern = pattern(pathname: "/a")
    table = { pattern => 1, Pattern => 2 }

    assert_equal 1, table[pattern]
    assert_equal 2, table[Pattern]
    assert_equal [pattern], [pattern, pattern].uniq
    assert_equal 1, Set[pattern, pattern].size
  end

  def test_a_result_and_an_init_work_as_hash_keys
    result = pattern(pathname: "/a").exec(init_input(pathname: "/a"))
    init = init(hash: "x")

    assert_equal 1, { result => 1 }[result]
    assert_equal 1, { init => 1 }[init]
    assert_equal "x", init.to_h.fetch(:hash)
  end

  def test_with_builds_a_new_pattern_from_changed_components
    first = pattern(pathname: "/a")
    other = pattern(pathname: "/b")
    changed = first.with(pathname: other.pathname)

    assert_equal "/b", Pattern.pathname(changed)
    assert changed.test(init_input(pathname: "/b"))
    assert_equal "/a", Pattern.pathname(first)
  end

  # A pattern holds the compiled pattern its components make, which no call
  # can replace: the crate's `UrlPattern` has the eight components alone
  # (src/lib.rs:290-300). The compiled value of another pattern is read
  # from the instance variable, the one way to hold it, since no public
  # method answers it.
  def test_no_public_call_takes_a_compiled_pattern
    parsed = pattern(pathname: "/a")
    compiled = pattern(pathname: "/b").instance_variable_get(:@native)

    [compiled, 1, nil].each do |native|
      error = assert_raises(ArgumentError) { Pattern.new(**parsed.to_h, native:) }
      assert_equal "unknown keyword: :native", error.message
      error = assert_raises(ArgumentError) { parsed.with(native:) }
      assert_equal "unknown keyword: :native", error.message
    end
    assert parsed.test(init_input(pathname: "/a"))
    refute parsed.test(init_input(pathname: "/b"))
  end

  def test_a_changed_pattern_matches_by_its_new_components_and_a_parsed_one_by_its_own
    parsed = pattern(pathname: "/a")
    changed = parsed.with(pathname: pattern(pathname: "/b").pathname)

    refute changed.test(init_input(pathname: "/a"))
    assert changed.test(init_input(pathname: "/b"))
    assert parsed.test(init_input(pathname: "/a"))
  end

  def test_a_pattern_built_from_components_matches_as_the_parsed_one_does
    parsed = pattern(pathname: "/users/:id")
    built = Pattern.new(**parsed.to_h)

    refute_equal parsed, built
    assert_equal "5", built.exec(init_input(pathname: "/users/5")).pathname.groups["id"]
  end

  def test_a_component_with_an_unusable_regexp_raises_the_crates_error_when_read
    component = pattern(pathname: "/a").pathname.with(regexp: nil)

    assert_raises(Error::RegExp) { component.regexp }
    assert_nil component.to_h.fetch(:regexp)
  end

  # The crate's `UrlPattern::parse` takes `options` with no default
  # (src/lib.rs:310-316), so a gem adds none.
  def test_parse_requires_its_options
    assert_raises(ArgumentError) { Pattern.parse(init) }
    assert_raises(ArgumentError) { Pattern.parse(init, regexp: String) }
    assert_instance_of Pattern, Pattern.parse(init, Options.default)
    assert_instance_of Pattern, Pattern.parse(init, Options.default, regexp: String)
  end

  def test_a_wrong_type_raises_type_error
    assert_raises(TypeError) { Pattern.parse(nil, Options.default) }
    assert_raises(TypeError) { Pattern.parse(init, nil) }
    assert_raises(TypeError) { pattern.test(init) }
    assert_raises(TypeError) { pattern.exec(nil) }
    assert_raises(TypeError) { init(pathname: 1) }
    assert_raises(TypeError) { init(base_url: "https://example.com/") }
    assert_raises(TypeError) { Input::Url.new("https://example.com/") }
    assert_raises(TypeError) { Input::Init.new(nil) }
  end

  def test_a_base_url_fills_in_the_missing_parts
    base = Ferro::Url::Url.parse("https://example.com/a/")
    pattern = Pattern.parse(init(pathname: "b", base_url: base), Options.default)

    assert_equal "/a/b", Pattern.pathname(pattern)
    assert_equal "example.com", Pattern.hostname(pattern)
  end

  def test_a_collection_during_a_parse_and_a_match_loses_nothing
    GC.stress = true
    pattern = pattern(pathname: "/users/:id", hostname: "*.example.com")
    result = pattern.exec(url_input("https://www.example.com/users/9"))
    error = assert_raises(Error::Parser) { Pattern.parse(init(pathname: "/:a/:a"), Options.default) }
  ensure
    GC.stress = false
    assert_equal "9", result.pathname.groups["id"]
    assert_equal [{ DuplicateName: "a" }], error.deconstruct
  end
end
