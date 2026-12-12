# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"

# The extension is marked Ractor-safe, and a frozen UrlPattern is shared
# with another Ractor as translation.md's "Sending to another Ractor" has
# it. A UrlPattern compiled with String or Quirks::EcmaRegexp holds a Rust
# value that is Send and Sync and not Clone, so a frozen one is shareable;
# one compiled with a class of the caller's holds the caller's Ruby
# objects, which are neither Send nor Sync, so it is refused, frozen or not
# (gems/urlpattern/docs/contributors/design.md, "Ractors").
#
# On Windows the script runs in a child process, because of the Ruby 4.0
# barrier bug that docs/contributors/design/translation.md describes ("Ruby
# 4.0's Ractor barrier on Windows"). Elsewhere it runs in this process.
class TestRactor < Minitest::Test
  include UrlpatternSuite

  # A class of the caller's own, on Ruby's Regexp, for a script to define.
  ONIG_REGEXP = <<~RUBY
    class OnigRegexp
      def self.syntax = Ferro::Urlpattern::RegexSyntax::Rust

      def self.parse(pattern, flags, _force_eval)
        new(Regexp.new(pattern, flags.include?("i") ? Regexp::IGNORECASE : nil))
      end

      def initialize(regexp) = @regexp = regexp
      def matches(text) = @regexp.match(text)&.captures
      def pattern_string = @regexp.source
    end
  RUBY

  private def run_script(script)
    return in_child(script) if Gem.win_platform?

    experimental = Warning[:experimental]
    Warning[:experimental] = false
    # A fresh binding each time, so one script's locals are not another's
    # outer variables, which a Ractor's block may not touch.
    JSON.parse(JSON.generate(eval(script, Object.new.instance_eval { binding })))
  ensure
    Warning[:experimental] = experimental unless Gem.win_platform?
  end

  # What a script that shares a pattern built with +regexp+ answers: whether
  # the pattern is shareable, what another Ractor's match of a URL finds,
  # and whether that Ractor holds the pattern itself, not a copy.
  private def share_a_pattern_compiled_with(regexp)
    run_script(<<~RUBY)
      init = Ferro::Urlpattern::UrlPatternInit.default.with(pathname: "/users/:id")
      pattern = Ractor.make_shareable(Ferro::Urlpattern::UrlPattern.parse(init, Ferro::Urlpattern::UrlPatternOptions.default, regexp: #{regexp}))
      found = Ractor.new(pattern) do |shared|
        url = Ferro::Url::Url.parse("https://example.com/users/7")
        [shared.exec(Ferro::Urlpattern::UrlPatternMatchInput::Url.new(url)).pathname.groups, shared.object_id]
      end.value
      [Ractor.shareable?(pattern), found.first, found.last == pattern.object_id]
    RUBY
  end

  # String stands for regex's Regex, which is Send and Sync, and
  # UrlPattern is not Clone (urlpattern 0.6.0 src/lib.rs:289-298), so
  # another Ractor holds the frozen pattern itself.
  def test_a_frozen_pattern_compiled_with_string_is_shared_with_another_ractor
    assert_equal [true, { "id" => "7" }, true], share_a_pattern_compiled_with("String")
  end

  def test_a_frozen_pattern_compiled_with_ecma_regexp_is_shared_with_another_ractor
    assert_equal [true, { "id" => "7" }, true], share_a_pattern_compiled_with("Ferro::Urlpattern::Quirks::EcmaRegexp")
  end

  # Until it is made shareable, a pattern holds a native value that is not
  # frozen. UrlPattern is not Clone, so no copy of that value exists to
  # send, and no hook makes one, as the translation table's Ractor row has
  # it: Ruby 4.0 finds no allocator to copy the native value with, and Ruby
  # 4.1 refuses the copy of the UrlPattern.
  def test_a_pattern_is_refused_to_another_ractor_until_it_is_made_shareable
    result = run_script(<<~RUBY)
      init = Ferro::Urlpattern::UrlPatternInit.default.with(pathname: "/users/:id")
      pattern = Ferro::Urlpattern::UrlPattern.parse(init, Ferro::Urlpattern::UrlPatternOptions.default)
      begin
        Ractor.new(pattern) { |copy| copy.class.name }.value
      rescue Ractor::Error, TypeError => e
        [e.class.name, e.message]
      end
    RUBY

    if RUBY_VERSION >= "4.1"
      assert_equal ["Ractor::Error", "can not copy Ferro::Urlpattern::UrlPattern object."], result
    else
      assert_equal ["TypeError", "allocator undefined for Ferro::Urlpattern::Native::Pattern"], result
    end
  end

  # The caller's objects are Ruby's, so the pattern that holds them is not
  # Send, and no Rust value stands for it in another Ractor. Ruby refuses
  # to make it shareable, since the native value that holds the caller's
  # objects is not shareable, and to copy it: Ruby 4.0 finds no allocator to
  # copy that native value with, and Ruby 4.1 refuses the copy of the
  # UrlPattern, as the translation table's Ractor row has it.
  def test_a_pattern_compiled_with_a_class_of_your_own_is_refused_to_another_ractor
    result = run_script(<<~RUBY)
      #{ONIG_REGEXP}
      init = Ferro::Urlpattern::UrlPatternInit.default.with(pathname: "/users/:id")
      pattern = Ferro::Urlpattern::UrlPattern.parse(init, Ferro::Urlpattern::UrlPatternOptions.default, regexp: OnigRegexp)
      refusals = [-> { Ractor.make_shareable(pattern) }, -> { Ractor.new(pattern) { |copy| copy.class.name }.value }].map do |attempt|
        attempt.call
      rescue Ractor::Error, TypeError => e
        [e.class.name, e.message]
      end
      [pattern.frozen?, Ractor.shareable?(pattern), refusals]
    RUBY

    frozen, shareable, (make_shareable, send_to_ractor) = result

    assert frozen
    refute shareable
    assert_equal "Ractor::Error", make_shareable.first
    assert_match(/\Acan not make shareable object for #<Ferro::Urlpattern::Native::CallerPattern:/, make_shareable.last)
    if RUBY_VERSION >= "4.1"
      assert_equal ["Ractor::Error", "can not copy Ferro::Urlpattern::UrlPattern object."], send_to_ractor
    else
      assert_equal ["TypeError", "allocator undefined for Ferro::Urlpattern::Native::CallerPattern"], send_to_ractor
    end
  end

  def test_a_child_runs_a_script_with_the_gem_and_ferro_url_loaded
    assert_equal ["/users/:id", "https://example.com/"], in_child(<<~RUBY)
      init = Ferro::Urlpattern::UrlPatternInit.default.with(pathname: "/users/:id")
      [Ferro::Urlpattern::UrlPattern.parse(init, Ferro::Urlpattern::UrlPatternOptions.default).pathname.pattern_string, Ferro::Url::Url.parse("https://example.com").as_str]
    RUBY
  end
end
