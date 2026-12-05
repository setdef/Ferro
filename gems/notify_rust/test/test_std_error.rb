# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# std's `Error` on notify-rust 4.19.0's `Error` (src/error.rs:80): the impl
# is empty, so `source` is `None`, `description` is std's text, and `cause`
# is `source()`. The translation table's row for std's `Error` gives each a
# counterpart.
class TestStdError < Minitest::Test
  include NotifySuite

  NotifyRust = Ferro::NotifyRust

  DESCRIPTION = "description() is deprecated; use Display"

  private def errors
    {
      "Error" => NotifyRust::Error.new("by hand"),
      "Msg" => NotifyRust::Error.from("it broke"),
      "SpecVersion" => NotifyRust::Error::SpecVersion.new("1.2"),
      "Conversion" => NotifyRust::Error::Conversion.new("x"),
      "ImplementationMissing" => NotifyRust::Error::ImplementationMissing.new,
      "Parse" => NotifyRust::Error::Parse.new("Parsing Error: invalid digit"),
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
      description = assert_deprecated(/warning: use the Display impl or to_string\(\)/) { error.description }

      assert_equal DESCRIPTION, description, name
      refute_equal error.message, description, name
    end
  end

  def test_description_answers_a_new_string_that_is_the_callers_own
    error = NotifyRust::Error::ImplementationMissing.new
    first = quietly { error.description }

    refute_same first, quietly { error.description }
    refute_predicate first, :frozen?
  end

  def test_description_works_on_a_frozen_error
    assert_equal DESCRIPTION, quietly { NotifyRust::Error::ImplementationMissing.new.freeze.description }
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
    errors.each_value { |error| assert_equal Exception, error.method(:cause).owner }
  end

  def test_cause_is_the_error_being_handled
    handled = IOError.new("the first")
    error = begin
      begin
        raise handled
      rescue IOError
        raise NotifyRust::Error::ImplementationMissing
      end
    rescue NotifyRust::Error => raised
      raised
    end

    assert_same handled, error.cause
  end

  class SubError < NotifyRust::Error::ImplementationMissing
  end

  def test_a_subclass_answers_its_kinds_text
    assert_equal DESCRIPTION, quietly { SubError.new.description }
  end
end
