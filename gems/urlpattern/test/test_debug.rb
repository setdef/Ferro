# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"

# `debug`, the crate's `Debug` text, which each type that derives it answers
# as Rust's `{:?}` formats it. Every expected text is what urlpattern 0.6.0
# printed for the same value.
class TestDebug < Minitest::Test
  include UrlpatternSuite

  NONE_INIT = "protocol: None, username: None, password: None, hostname: None, port: None, pathname: None, search: None, hash: None, base_url: None"
  URL = "Url { scheme: \"https\", cannot_be_a_base: false, username: \"\", password: None, host: Some(Domain(\"a.example\")), port: None, path: \"/b\", query: Some(\"c\"), fragment: Some(\"d\") }"

  def test_the_options_of_a_pattern
    assert_equal "UrlPatternOptions { regex_syntax: Rust, ignore_case: false }", Options.default.debug
    assert_equal "UrlPatternOptions { regex_syntax: EcmaScript, ignore_case: true }",
      Options.new(regex_syntax: Ferro::Urlpattern::RegexSyntax::EcmaScript, ignore_case: true).debug
  end

  def test_an_init_shows_each_field_as_rust_shows_an_option_of_a_string
    assert_equal "UrlPatternInit { #{NONE_INIT} }", Init.default.debug
    assert_equal "UrlPatternInit { #{NONE_INIT.sub('pathname: None', 'pathname: Some("/a\\"b#{")')} }", init(pathname: '/a"b#{').debug
  end

  def test_an_init_shows_its_base_url_as_the_url_crate_does
    base = Ferro::Url::Url.parse("https://a.example/b?c#d")

    assert_equal "UrlPatternInit { #{NONE_INIT.sub('base_url: None', "base_url: Some(#{URL})")} }", Init.default.with(base_url: base).debug
  end

  def test_a_match_input_names_its_variant_and_shows_its_field
    assert_equal "Init(UrlPatternInit { #{NONE_INIT} })", Input::Init.new(Init.default).debug
    assert_equal "Url(#{URL})", Input::Url.new(Ferro::Url::Url.parse("https://a.example/b?c#d")).debug
  end
end
