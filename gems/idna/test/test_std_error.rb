# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# std's `Error` on idna 1.1.0's `Errors` (src/lib.rs:75, :78): both impls
# are empty, so `source` is `None`, `description` is std's text, and `cause`
# is `source()`. The translation table's row for std's `Error` gives each a
# counterpart.
class TestStdError < Minitest::Test
  include IdnaSuite

  DESCRIPTION = "description() is deprecated; use Display"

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
    errors = Idna::Errors.new
    description = assert_deprecated(/warning: Ferro::Idna::Errors#description is deprecated: use the Display impl or to_string\(\)/) do
      errors.description
    end

    assert_equal DESCRIPTION, description
    refute_equal errors.message, description
  end

  def test_description_is_the_same_for_every_errors
    assert_equal DESCRIPTION, quietly { Idna::Errors.new("no such label").description }
    assert_equal DESCRIPTION, quietly { Idna::Errors.default.description }
  end

  def test_description_answers_a_new_string_that_is_the_callers_own
    errors = Idna::Errors.new
    first = quietly { errors.description }

    refute_same first, quietly { errors.description }
    refute_predicate first, :frozen?
  end

  def test_description_works_on_a_frozen_errors
    assert_equal DESCRIPTION, quietly { Idna::Errors.new.freeze.description }
  end

  def test_source_answers_nil_where_the_impl_keeps_the_default
    assert_nil Idna::Errors.new.source
  end

  def test_source_is_no_deprecated_method
    deprecated = Warning[:deprecated]
    Warning[:deprecated] = true
    assert_silent { Idna::Errors.new.source }
  ensure
    Warning[:deprecated] = deprecated
  end

  # On an exception class Rust's `cause` is Ruby's own `Exception#cause`,
  # which the gem does not override.
  def test_cause_is_rubys_own
    assert_equal Exception, Idna::Errors.instance_method(:cause).owner
  end

  def test_cause_is_the_error_being_handled
    handled = IOError.new("the first")
    error = begin
      begin
        raise handled
      rescue IOError
        raise Idna::Errors
      end
    rescue Idna::Errors => raised
      raised
    end

    assert_same handled, error.cause
  end

  class SubErrors < Idna::Errors
  end

  def test_a_subclass_is_warned_by_its_own_name
    assert_deprecated(/warning: TestStdError::SubErrors#description is deprecated/) do
      assert_equal DESCRIPTION, SubErrors.new.description
    end
  end
end
