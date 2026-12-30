# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"

# A Ferro::Url::Url reaches urlpattern as url's Url, the value ferro-url's
# library holds, and a Url urlpattern answers is one ferro-url takes, with
# no conversion through text on either way
# (docs/contributors/design.md, "A Url crosses as itself").
class TestUrl < Minitest::Test
  include UrlpatternSuite

  # A Url whose text methods raise, so that a crossing through text fails.
  class Untextable < Ferro::Url::Url
    def to_s
      raise "a Url crossed as text"
    end

    def as_str
      raise "a Url crossed as text"
    end
  end

  private def untextable
    Untextable.parse("https://example.com/users/1")
  end

  def test_a_url_to_match_crosses_without_its_text
    assert pattern(pathname: "/users/:id").test(Input::Url.new(untextable))
  end

  def test_a_base_url_of_an_init_crosses_without_its_text
    parsed = pattern(pathname: ":id", base_url: untextable)

    assert_equal "example.com", parsed.hostname.pattern_string
  end

  def test_a_base_url_of_a_constructor_string_crosses_without_its_text
    parsed = Init.parse_constructor_string(String, "/posts", untextable)

    assert_equal "/posts", parsed.pathname
  end

  # The crate takes each Url by value, so no later change to a caller's
  # reaches the value that holds it.
  def test_an_init_and_a_match_input_hold_a_frozen_copy_of_their_url
    url = Ferro::Url::Url.parse("https://example.com/a")
    held = [init(base_url: url).base_url, Input::Url.new(url).to_a.first]

    url.set_path("/b")

    assert_equal %w[https://example.com/a https://example.com/a], held.map(&:as_str)
    assert_equal [true, true], held.map(&:frozen?)
    refute_predicate url, :frozen?
  end

  # With Url.parse gone, a Url urlpattern answers can't have come from text.
  def test_a_url_urlpattern_answers_is_not_parsed_from_text
    answered = in_child(<<~RUBY)
      base = Ferro::Url::Url.parse("https://example.com/a")
      Ferro::Url::Url.singleton_class.undef_method(:parse)
      init = Ferro::Urlpattern::UrlPatternInit.parse_constructor_string(String, "/posts", base)
      quirks = Ferro::Urlpattern::Quirks
      input = quirks::StringOrInit::String.new("https://example.com/b")
      match_input, = quirks.process_match_input(input, nil)
      [init.base_url.as_str, match_input.to_a.first.as_str]
    RUBY

    assert_equal %w[https://example.com/a https://example.com/b], answered
  end
end
