# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

using Ferro::Url::StringConversion

#--
# SPDX-SnippetBegin
# SPDX-License-Identifier: MIT OR Apache-2.0
# SPDX-SnippetCopyrightText: 2013-2025 The rust-url developers
# SPDX-SnippetComment: the example of url 2.5.9 src/lib.rs:661-673
#++

# url 2.5.9 implements From<Url> for String (src/lib.rs:2801-2806), which
# takes the Url by value and answers its serialization. String is a core
# class, so the gem binds it as a refinement, String.from
# (doc/contributors/design/gems/url.md, "Conversions").
class TestStringConversion < Minitest::Test
  include UrlSuite

  # src/lib.rs:661-673, into_string's example: `String::from(url)`.
  def test_string_from_answers_the_serialization
    url_str = "https://example.net/"
    link = Url.parse(url_str)

    assert_equal url_str, String.from(link)
  end

  def test_string_from_answers_a_string_of_the_callers_own
    text = String.from(url("https://example.net/"))

    assert_instance_of String, text
    refute_predicate text, :frozen?
    assert_equal Encoding::UTF_8, text.encoding
  end

  # Rust moves the Url into the call, as into_string takes it (the
  # consumed-value row of doc/contributors/design/translation.md).
  def test_string_from_consumes_a_url_that_is_not_frozen
    link = url("https://example.net/a")

    String.from(link)
    error = assert_raises(IOError) { link.as_str }

    assert_equal "Ferro::Url::Url consumed by String.from", error.message
    assert_raises(IOError) { link.set_path("/b") }
    assert_raises(IOError) { String.from(link) }
    assert_raises(IOError) { url("https://example.net/").make_relative(link) }
  end

  def test_string_from_does_not_consume_a_frozen_url
    link = url("https://example.net/a").freeze

    assert_equal "https://example.net/a", String.from(link)
    assert_equal "https://example.net/a", String.from(link)
    assert_equal "https://example.net/a", link.as_str
  end

  # From<Url> is not deprecated, so String.from warns of nothing, where
  # into_string does.
  def test_string_from_does_not_warn
    deprecated = Warning[:deprecated]
    Warning[:deprecated] = true

    assert_output("", "") { String.from(url("https://example.net/")) }
  ensure
    Warning[:deprecated] = deprecated
  end

  def test_string_from_refuses_what_is_no_url
    error = assert_raises(TypeError) { String.from("https://example.net/") }

    assert_equal "wrong argument type String (expected Ferro::Url::Url)", error.message
    assert_raises(TypeError) { String.from(nil) }
  end
end

#--
# SPDX-SnippetEnd
#++
