# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# std's `Error` on url 2.5.9's `ParseError` (src/parser.rs:82, :85): both
# impls are empty, so `source` is `None`, `description` is std's text, and
# `cause` is `source()`. The translation table's row for std's `Error` gives
# each a counterpart.
class TestStdError < Minitest::Test
  include UrlSuite

  DESCRIPTION = "description() is deprecated; use Display"

  VARIANTS = %i[
    EmptyHost
    IdnaError
    InvalidPort
    InvalidIpv4Address
    InvalidIpv6Address
    InvalidDomainCharacter
    RelativeUrlWithoutBase
    RelativeUrlWithCannotBeABaseBase
    SetHostOnCannotBeABaseUrl
    Overflow
].freeze

  private def each_variant(&)
    VARIANTS.each { |name| yield name, U::ParseError.const_get(name).new }
  end

  # Asserts that the block warns, as a deprecated method does when Ruby's
  # deprecation warnings are on, and says nothing when they are off, and
  # answers the block's value.
  private def assert_deprecated(pattern)
    deprecated = Warning[:deprecated]
    Warning[:deprecated] = true
    value = nil
    assert_output(nil, pattern) { value = yield }
    Warning[:deprecated] = false
    assert_silent { yield }
    value
  ensure
    Warning[:deprecated] = deprecated
  end

  def test_description_answers_the_text_std_gives_where_an_impl_keeps_the_default
    each_variant do |name, error|
      description = assert_deprecated(/warning: Ferro::Url::ParseError::#{name}#description is deprecated: use the Display impl or to_string\(\)/) do
        error.description
      end

      assert_equal DESCRIPTION, description, name
      refute_equal error.message, description, name
    end
  end

  def test_description_answers_a_new_string_that_is_the_callers_own
    error = U::ParseError::EmptyHost.new
    first = quietly { error.description }

    refute_same first, quietly { error.description }
    refute_predicate first, :frozen?
  end

  def test_description_works_on_a_frozen_error
    assert_equal DESCRIPTION, quietly { U::ParseError::InvalidPort.new.freeze.description }
  end

  def test_source_answers_nil_where_the_impl_keeps_the_default
    each_variant { |name, error| assert_nil error.source, name }
  end

  def test_source_is_no_deprecated_method
    deprecated = Warning[:deprecated]
    Warning[:deprecated] = true
    assert_silent { each_variant { |_, error| error.source } }
  ensure
    Warning[:deprecated] = deprecated
  end

  # On an exception class Rust's `cause` is Ruby's own `Exception#cause`,
  # which the gem does not override.
  def test_cause_is_rubys_own
    assert_equal Exception, U::ParseError.instance_method(:cause).owner
    each_variant { |_, error| assert_equal Exception, error.method(:cause).owner }
  end

  def test_cause_is_the_error_being_handled
    handled = IOError.new("the first")
    error = begin
      begin
        raise handled
      rescue IOError
        raise U::ParseError::EmptyHost
      end
    rescue U::ParseError => raised
      raised
    end

    assert_same handled, error.cause
  end

  # The base class stands for a variant the gem has no class for, and the
  # impl is the same for every variant.
  def test_the_base_class_answers_as_any_variant_does
    error = U::ParseError.new("a later variant")

    assert_equal DESCRIPTION, quietly { error.description }
    assert_nil error.source
  end

  class SubError < U::ParseError::InvalidPort
  end

  def test_a_subclass_is_warned_by_its_own_name_and_answers_its_variants_text
    assert_deprecated(/warning: TestStdError::SubError#description is deprecated/) do
      assert_equal DESCRIPTION, SubError.new.description
    end
  end

  private def quietly
    deprecated = Warning[:deprecated]
    Warning[:deprecated] = false
    yield
  ensure
    Warning[:deprecated] = deprecated
  end
end
