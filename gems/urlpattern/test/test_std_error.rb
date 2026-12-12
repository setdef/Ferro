# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"

# std's `Error` on urlpattern 0.6.0's `Error` (src/error.rs:35): the impl is
# empty, so `source` is `None`, `description` is std's text, and `cause` is
# `source()`. The translation table's row for std's `Error` gives each a
# counterpart.
class TestStdError < Minitest::Test
  include UrlpatternSuite

  DESCRIPTION = "description() is deprecated; use Display"

  private def errors
    {
      "BaseUrlRequired" => Error::BaseUrlRequired.new,
      "BaseUrlWithInit" => Error::BaseUrlWithInit.new,
      "Tokenizer" => Error::Tokenizer.new(:InvalidName, 1),
      "Parser" => Error::Parser.new({ DuplicateName: "a" }),
      "Url" => Error::Url.new(Ferro::Url::ParseError::EmptyHost.new),
      "RegExp" => Error::RegExp.new(nil),
    }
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

  private def quietly
    deprecated = Warning[:deprecated]
    Warning[:deprecated] = false
    yield
  ensure
    Warning[:deprecated] = deprecated
  end

  def test_description_answers_the_text_std_gives_where_an_impl_keeps_the_default
    errors.each do |name, error|
      pattern = /warning: #{Regexp.escape(error.class.name)}#description is deprecated: use the Display impl or to_string\(\)/
      description = assert_deprecated(pattern) { error.description }

      assert_equal DESCRIPTION, description, name
      refute_equal error.message, description, name
    end
  end

  def test_description_answers_a_new_string_that_is_the_callers_own
    error = Error::BaseUrlRequired.new
    first = quietly { error.description }

    refute_same first, quietly { error.description }
    refute_predicate first, :frozen?
  end

  def test_description_works_on_a_frozen_error
    assert_equal DESCRIPTION, quietly { Error::BaseUrlRequired.new.freeze.description }
  end

  def test_source_answers_nil_where_the_impl_keeps_the_default
    errors.each { |name, error| assert_nil error.source, name }
  end

  def test_source_is_no_deprecated_method
    deprecated = Warning[:deprecated]
    Warning[:deprecated] = true
    assert_silent { errors.each_value(&:source) }
  ensure
    Warning[:deprecated] = deprecated
  end

  # On an exception class Rust's `cause` is Ruby's own `Exception#cause`,
  # which the gem does not override.
  def test_cause_is_rubys_own
    assert_equal Exception, Error.instance_method(:cause).owner
    errors.each_value { |error| assert_equal Exception, error.method(:cause).owner }
  end

  def test_cause_is_the_error_being_handled
    handled = IOError.new("the first")
    error = begin
      begin
        raise handled
      rescue IOError
        raise Error::BaseUrlRequired
      end
    rescue Error => raised
      raised
    end

    assert_same handled, error.cause
  end

  # The base class is no variant of the crate's, and the impl is the same
  # for every variant.
  def test_the_base_class_answers_as_any_variant_does
    error = Error.new("by hand")

    assert_equal DESCRIPTION, quietly { error.description }
    assert_nil error.source
  end

  class SubError < Error::BaseUrlRequired
  end

  def test_a_subclass_is_warned_by_its_own_name_and_answers_its_variants_text
    assert_deprecated(/warning: TestStdError::SubError#description is deprecated/) do
      assert_equal DESCRIPTION, SubError.new.description
    end
  end
end
