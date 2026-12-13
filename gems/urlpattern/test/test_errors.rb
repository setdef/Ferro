# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"

# The exception classes, one for each variant of the crate's `Error`, and the
# values pattern matching reads from them. The crate's `Display` texts that
# the Ruby side copies are pinned in the extension's Rust tests.
class TestErrors < Minitest::Test
  include UrlpatternSuite

  def test_every_variant_is_a_subclass_of_error
    %i[BaseUrlRequired BaseUrlWithInit Tokenizer Parser Url RegExp].each do |name|
      assert_operator Error.const_get(name, false), :<, Error
    end
    assert_operator Error, :<, StandardError
  end

  def test_a_relative_pattern_string_without_a_base_raises_base_url_required
    error = assert_raises(Error::BaseUrlRequired) { Init.parse_constructor_string(String, "/users", nil) }

    assert_equal "a relative input without a base URL is not valid", error.message
  end

  def test_the_tokenizer_error_carries_its_reason_and_position
    error = assert_raises(Error::Tokenizer) { pattern(pathname: "/:") }

    assert_equal "tokenizer error: invalid name; must be at least length 1 (at char 1)", error.message
    assert_equal [:InvalidName, 1], error.deconstruct
    assert_equal error.deconstruct, error.to_a
    case error
    in Error::Tokenizer[reason, position]
      assert_equal [:InvalidName, 1], [reason, position]
    end
  end

  def test_an_incomplete_escape_and_an_invalid_regex_are_the_crates_reasons
    escape = assert_raises(Error::Tokenizer) { pattern(pathname: "/\\") }
    regex = assert_raises(Error::Tokenizer) { pattern(pathname: "/(?:a)") }

    assert_equal [:IncompleteEscapeCode, 1], escape.to_a
    assert_equal "tokenizer error: incomplete escape code (at char 1)", escape.message
    assert_equal({ InvalidRegex: "must not start with ?, and may only contain ascii" }, regex.to_a.first)
    assert_equal "tokenizer error: invalid regex: must not start with ?, and may only contain ascii (at char 1)", regex.message
  end

  def test_the_parser_error_carries_the_crates_parser_error
    duplicate = assert_raises(Error::Parser) { pattern(pathname: "/:a/:a") }
    expected = assert_raises(Error::Parser) { pattern(pathname: "/{") }

    assert_equal [{ DuplicateName: "a" }], duplicate.to_a
    assert_equal "parser error: pattern contains duplicate name a", duplicate.message
    assert_equal [{ ExpectedToken: %i[Close End] + [""] }], expected.to_a
    assert_equal "parser error: expected token Close, found '' of type End", expected.message
  end

  # Rust's Debug text writes these as escapes (`\n`, `\u{301}`), and the crate's
  # Display writes the character itself.
  def test_a_found_token_holds_the_characters_the_crate_prints
    ["b\nc", "b\tc", "b\rc", "b\0c", "b\u007fc", "b'c", "b\"c", "b\\c", "b\\nc"].each do |value|
      error = assert_raises(Error::Parser) { pattern(pathname: "{(a)(#{value})}") }

      assert_equal [{ ExpectedToken: [:Close, :Regexp, value] }], error.to_a
      assert_equal "parser error: expected token Close, found '#{value}' of type Regexp", error.message
    end
  end

  def test_a_duplicate_name_holds_the_characters_the_crate_prints
    name = "a\u0301"
    error = assert_raises(Error::Parser) { pattern(pathname: "/:#{name}/:#{name}") }

    assert_equal [{ DuplicateName: name }], error.to_a
    assert_equal "parser error: pattern contains duplicate name #{name}", error.message
  end

  def test_the_url_error_carries_ferro_urls_parse_error
    error = assert_raises(Error::Url) { pattern(hostname: "a b") }

    assert_instance_of Ferro::Url::ParseError::InvalidDomainCharacter, error.to_a.first
    assert_equal "invalid domain character", error.message
  end

  def test_the_regexp_error_carries_nil_for_the_crates_unit
    error = assert_raises(Error::RegExp) { pattern(pathname: "/(\\1)") }

    assert_equal [nil], error.to_a
    assert_equal "regexp error", error.message
  end

  def test_a_variant_built_by_hand_has_the_crates_message
    assert_equal "specifying both an init object, and a separate base URL is not valid", Error::BaseUrlWithInit.new.message
    assert_equal "regexp error", Error::RegExp.new(nil).message
    assert_equal "tokenizer error: invalid name; must be at least length 1 (at char 3)", Error::Tokenizer.new(:InvalidName, 3).message
    assert_equal "empty host", Error::Url.new(Ferro::Url::ParseError::EmptyHost.new).message
  end

  def test_a_variant_checks_its_values
    assert_raises(ArgumentError) { Error::Tokenizer.new(:InvalidName) }
    assert_raises(TypeError) { Error::Tokenizer.new(:InvalidName, "3") }
    assert_raises(ArgumentError) { Error::Parser.new }
    assert_raises(TypeError) { Error::Url.new("empty host") }
    assert_raises(TypeError) { Error::RegExp.new(1) }
    assert_raises(ArgumentError) { Error::RegExp.new }
  end

  # A reason or a parser error is a value of the crate's own type, in
  # serde's form, so any other Symbol or Hash is the wrong type.
  def test_a_reason_or_a_parser_error_of_another_shape_raises_type_error
    assert_raises(TypeError) { Error::Tokenizer.new(:InvalidRegex, 3) }
    assert_raises(TypeError) { Error::Tokenizer.new({ InvalidRegex: :text }, 3) }
    assert_raises(TypeError) { Error::Tokenizer.new({ InvalidRegex: "x", other: 1 }, 3) }
    assert_raises(TypeError) { Error::Parser.new(:DuplicateName) }
    assert_raises(TypeError) { Error::Parser.new({ ExpectedToken: %i[Close End] }) }
    assert_equal [{ ExpectedToken: [:Close, :End, "x"] }], Error::Parser.new({ ExpectedToken: [:Close, :End, "x"] }).to_a
  end

  def test_a_pattern_the_crate_cannot_compile_raises_instead_of_ending_the_process
    assert_raises(Error::RegExp) { pattern(pathname: "/(\\p{Foo})") }
  end
end
