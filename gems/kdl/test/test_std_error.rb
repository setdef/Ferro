# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: Apache-2.0
#++

require "test_helper"

# std's `Error` on the four types kdl 6.7.1 defines that implement it:
# `KdlError` (src/error.rs:50), `KdlDiagnostic` (:97), `de::Error`
# (src/de.rs:285), and `se::Error` (src/se.rs:54). Each keeps the trait's
# defaults, so `source` is `None`, `description` is std's text, and `cause`
# is `source()`; the translation table's row for std's `Error` gives each a
# counterpart.
class TestStdError < Minitest::Test
  include KdlSuite

  DESCRIPTION = "description() is deprecated; use Display"

  DESCRIPTION_NOTE = "use the Display impl or to_string()"

  CAUSE_NOTE = "replaced by Error::source, which can support downcasting"

  private def kdl_error
    Kdl::KdlError.new(input: "foo 1.", diagnostics: [diagnostic])
  end

  private def diagnostic
    Kdl::KdlDiagnostic.new(input: "foo 1.", span: 4...6, message: "not float", label: nil, help: nil, severity: :Error)
  end

  private def de_error
    Kdl::De::Error.new("expected a port")
  end

  private def se_error
    assert_raises(Kdl::Se::Error) { Kdl::Se.to_string({ "a" => [[1]] }) }
  end

  private def errors
    { "KdlError" => kdl_error, "KdlDiagnostic" => diagnostic, "De::Error" => de_error, "Se::Error" => se_error }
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
    errors.each do |name, error|
      description = assert_deprecated(/warning: #{Regexp.escape(error.class.name)}#description is deprecated: #{Regexp.escape(DESCRIPTION_NOTE)}/) do
        error.description
      end

      assert_equal DESCRIPTION, description, name
    end
  end

  def test_the_description_is_not_the_message
    refute_equal kdl_error.message, quietly { kdl_error.description }
  end

  def test_description_answers_a_new_string_that_is_the_callers_own
    first = quietly { kdl_error.description }
    second = quietly { kdl_error.description }

    refute_same first, second
    refute_predicate first, :frozen?
  end

  def test_description_works_on_a_frozen_error
    error = kdl_error.freeze

    assert_equal DESCRIPTION, quietly { error.description }
  end

  def test_source_answers_nil_where_the_impl_keeps_the_default
    errors.each do |name, error|
      assert_nil error.source, name
    end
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
  def test_cause_of_an_exception_is_rubys_own
    [Kdl::KdlError, Kdl::De::Error, Kdl::Se::Error].each do |klass|
      assert_equal Exception, klass.instance_method(:cause).owner, klass.name
    end
  end

  def test_cause_of_an_exception_is_the_error_being_handled
    handled = IOError.new("the first")
    error = begin
      begin
        raise handled
      rescue IOError
        raise Kdl::De::Error, "the second"
      end
    rescue Kdl::De::Error => raised
      raised
    end

    assert_same handled, error.cause
    assert_nil de_error.cause
  end

  # `KdlDiagnostic` is a `Data` class, no exception, so it has no
  # `Exception#cause`: it answers what `source` answers.
  def test_cause_of_a_diagnostic_answers_what_source_answers
    note = /warning: Ferro::Kdl::KdlDiagnostic#cause is deprecated: #{Regexp.escape(CAUSE_NOTE)}/

    assert_nil assert_deprecated(note) { diagnostic.cause }
    assert_nil diagnostic.source
  end

  class SubError < Kdl::De::Error
  end

  def test_a_subclass_is_warned_by_its_own_name
    assert_deprecated(/warning: TestStdError::SubError#description is deprecated/) { SubError.new("x").description }
  end

  private def quietly
    deprecated = Warning[:deprecated]
    Warning[:deprecated] = false
    yield
  ensure
    Warning[:deprecated] = deprecated
  end
end
