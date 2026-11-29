# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# url's types are Send and Sync and the extension keeps no Ruby value in a
# static, so the extension is marked Ractor-safe, and a frozen Url and
# url's values may cross Ractors (plan 005, decision 18). Without
# rb_ext_ractor_safe, every native call from a non-main Ractor raises
# Ractor::UnsafeError.
#
# On Windows the script runs in a child process, because of the Ruby 4.0
# barrier bug plan 001 found. Elsewhere it runs in this process.
class TestRactor < Minitest::Test
  include UrlSuite

  private def run_script(script)
    return in_child(script) if Gem.win_platform?

    experimental = Warning[:experimental]
    Warning[:experimental] = false
    # A fresh binding each time, so one script's locals are not another's
    # outer variables, which a Ractor's block may not touch.
    eval(script, Object.new.instance_eval { binding })
  ensure
    Warning[:experimental] = experimental unless Gem.win_platform?
  end

  def test_another_ractor_parses_and_changes_urls
    result = run_script(<<~RUBY)
      Ractor.new do
        url = Ferro::Url::Url.parse("https://Bücher.example/a")
        url.query_pairs_mut.append_pair("q", "1")
        [url.as_str, url.host.to_s, url[Ferro::Url::Position::BeforePath..]]
      end.value
    RUBY

    assert_equal ["https://xn--bcher-kva.example/a?q=1", "xn--bcher-kva.example", "/a?q=1"], result
  end

  # Ruby 4.0 copies an unshareable object for another Ractor with clone,
  # which runs initialize_copy; Ruby 4.1 copies a typed data object only
  # through its Marshal hooks (plan 019, decision 10). Rust's Url and Parse
  # are Clone and Copy, and Send, so a Rust caller hands a copy to another
  # thread, and the other Ractor gets one here, which changes apart from the
  # original.
  def test_a_url_that_is_not_frozen_arrives_in_another_ractor_as_its_own_copy
    result = run_script(<<~RUBY)
      url = Ferro::Url::Url.parse("https://example.com/a?q=1")
      changed = Ractor.new(url) do |copy|
        copy.set_path("/b")
        copy.query_pairs_mut.append_pair("r", "2")
        [copy.as_str, copy.frozen?]
      end.value
      [changed, url.as_str, url.frozen?]
    RUBY

    assert_equal [["https://example.com/b?q=1&r=2", false], "https://example.com/a?q=1", false], result
  end

  def test_a_path_segments_mut_arrives_in_another_ractor_as_its_own_copy
    result = run_script(<<~RUBY)
      url = Ferro::Url::Url.parse("https://example.com/a")
      segments = url.path_segments_mut
      pushed = Ractor.new(segments) { |copy| copy.push("b").debug }.value
      [pushed, segments.debug, url.as_str]
    RUBY

    assert_includes result.first, 'path: "/a/b"'
    refute_includes result[1], "/a/b"
    assert_equal "https://example.com/a", result.last
  end

  def test_a_parse_arrives_in_another_ractor_where_it_stands_and_moves_apart
    result = run_script(<<~RUBY)
      pairs = Ferro::Url::FormUrlencoded.parse("a=1&b=2&c=3")
      pairs.next
      rest = Ractor.new(pairs) { |copy| [copy.next, copy.next, copy.next] }.value
      [rest, pairs.next]
    RUBY

    assert_equal [[["b", "2"], ["c", "3"], nil], ["b", "2"]], result
  end

  def test_a_frozen_url_and_urls_values_are_shareable
    result = run_script(<<~RUBY)
      url = Ferro::Url::Url.parse("https://example.com:8443/a")
      values = Ractor.make_shareable([url, url.origin, url.host, Ferro::Url::Position::AfterPath,
        Ferro::Url::SyntaxViolation::Backslash])
      Ractor.new(values) do |shared, origin, host, position, violation|
        [shared.join("b").as_str, origin.ascii_serialization, host.to_s, shared[...position], violation.to_s,
          shared.frozen?]
      end.value
    RUBY

    assert_equal [
      "https://example.com:8443/b",
      "https://example.com:8443",
      "example.com",
      "https://example.com:8443/a",
      "backslash",
      true,
], result
  end
end
