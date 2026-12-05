# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# std's `Error` on arboard 3.7.0's `Error` (src/common.rs:67): the impl is
# empty, so `source` is `None`, `description` is std's text, and `cause` is
# `source()`. The translation table's row for std's `Error` gives each a
# counterpart, and its row for a field and a method of one name settles
# `Unknown`, whose field is `description`: std's method is the class method.
class TestStdError < Minitest::Test
  include ClipboardSuite

  DESCRIPTION = "description() is deprecated; use Display"

  PLAIN = %i[ContentNotAvailable ClipboardNotSupported ClipboardOccupied ConversionFailure].freeze

  private def plain_errors
    PLAIN.to_h { |name| [name, Ferro::Arboard::Error.const_get(name).new] }
  end

  private def every_error
    plain_errors.merge(Unknown: Ferro::Arboard::Error::Unknown.new("pasteboard unavailable"))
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

  # std's method is the class method only, so no instance answers it
  # under that name.
  def test_no_variant_but_unknown_answers_description_on_the_instance
    plain_errors.each_value { |error| refute_respond_to error, :description }
  end

  # An `Unknown` has a field named `description`, so by the table's row for
  # a field and a method of one name the field keeps the name on the
  # instance, and std's method is a method of the class.
  def test_the_field_of_unknown_keeps_the_name_description
    error = Ferro::Arboard::Error::Unknown.new("pasteboard unavailable")

    assert_silent { assert_equal "pasteboard unavailable", error.description }
  end

  def test_the_class_method_answers_the_text_std_gives_for_every_error
    every_error.each do |name, error|
      description = assert_deprecated(/warning: Ferro::Arboard::Error.description is deprecated: use the Display impl or to_string\(\)/) do
        Ferro::Arboard::Error.description(error)
      end

      assert_equal DESCRIPTION, description, name
    end
  end

  def test_the_class_method_takes_an_arboard_error_only
    error = assert_raises(TypeError) { Ferro::Arboard::Error.description("an error") }

    assert_equal "wrong argument type String (expected Ferro::Arboard::Error)", error.message
  end

  def test_the_class_method_answers_for_a_base_error_made_by_hand
    assert_equal DESCRIPTION, quietly { Ferro::Arboard::Error.description(Ferro::Arboard::Error.new("by hand")) }
  end

  def test_description_answers_a_new_string_that_is_the_callers_own
    error = Ferro::Arboard::Error::ClipboardOccupied.new
    first = quietly { Ferro::Arboard::Error.description(error) }

    refute_same first, quietly { Ferro::Arboard::Error.description(error) }
    refute_predicate first, :frozen?
  end

  def test_description_works_on_a_frozen_error
    assert_equal DESCRIPTION, quietly { Ferro::Arboard::Error.description(Ferro::Arboard::Error::ClipboardOccupied.new.freeze) }
  end

  def test_source_answers_nil_where_the_impl_keeps_the_default
    every_error.each { |name, error| assert_nil error.source, name }
    assert_nil Ferro::Arboard::Error.new("by hand").source
  end

  def test_source_is_no_deprecated_method
    deprecated = Warning[:deprecated]
    Warning[:deprecated] = true
    assert_silent { every_error.each_value(&:source) }
  ensure
    Warning[:deprecated] = deprecated
  end

  # On an exception class Rust's `cause` is Ruby's own `Exception#cause`,
  # which the gem does not override.
  def test_cause_is_rubys_own
    assert_equal Exception, Ferro::Arboard::Error.instance_method(:cause).owner
    every_error.each_value { |error| assert_equal Exception, error.method(:cause).owner }
  end

  def test_cause_is_the_error_being_handled
    handled = IOError.new("the first")
    error = begin
      begin
        raise handled
      rescue IOError
        raise Ferro::Arboard::Error::ClipboardOccupied
      end
    rescue Ferro::Arboard::Error => raised
      raised
    end

    assert_same handled, error.cause
  end

  class SubError < Ferro::Arboard::Error::ClipboardOccupied
  end

  def test_the_class_method_answers_for_a_subclass_of_a_variant
    assert_equal DESCRIPTION, quietly { Ferro::Arboard::Error.description(SubError.new) }
  end

  private def quietly
    deprecated = Warning[:deprecated]
    Warning[:deprecated] = false
    yield
  ensure
    Warning[:deprecated] = deprecated
  end
end
