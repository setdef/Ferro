# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0 OR MIT
#++

require "test_helper"

# std's `Error` on global-hotkey 0.11.0's two error types, `Error`
# (src/error.rs:11) and `hotkey::HotKeyParseError` (src/hotkey.rs:38), which
# thiserror derives. It derives only `source`, so `description` is std's text
# and `cause` is `source()`; no variant holds a source (an `OsError` is
# transparent to an `io::Error`, which has none here). The same holds for the
# four error types of other crates that global-hotkey's API hands out:
# crossbeam-channel 0.5.17's `RecvError`, `TryRecvError`, and
# `RecvTimeoutError` (src/err.rs:288, 299, 336, each an empty `impl Error`),
# and keyboard-types 0.8.3's
# `UnrecognizedCodeError` (src/code.rs:954). The translation table's row for
# std's `Error` gives each a counterpart.
class TestStdError < Minitest::Test
  include HotkeySuite

  DESCRIPTION = "description() is deprecated; use Display"

  Error = Ferro::GlobalHotkey::Error
  Parse = Ferro::GlobalHotkey::Hotkey::HotKeyParseError
  Receiver = Ferro::GlobalHotkey::GlobalHotKeyEventReceiver

  private def hotkey
    Ferro::GlobalHotkey::Hotkey::HotKey.new(Ferro::GlobalHotkey::Hotkey::Modifiers::SHIFT,
      Ferro::GlobalHotkey::Hotkey::Code::KeyD)
  end

  private def errors
    {
      "OsError(errno)" => Error::OsError.new(Errno::EACCES.new),
      "OsError(text)" => Error::OsError.new(IOError.new("custom")),
      "HotKeyParseError" => Error::HotKeyParseError.new(Parse::UnsupportedKey.new("Nope")),
      "FailedToRegister" => Error::FailedToRegister.new("F24"),
      "FailedToUnRegister" => Error::FailedToUnRegister.new(hotkey),
      "AlreadyRegistered" => Error::AlreadyRegistered.new(hotkey),
      "FailedToWatchMediaKeyEvent" => Error::FailedToWatchMediaKeyEvent.new,
      "Parse::UnsupportedKey" => Parse::UnsupportedKey.new("Nope"),
      "Parse::EmptyToken" => Parse::EmptyToken.new("a++b"),
      "Parse::InvalidFormat" => Parse::InvalidFormat.new("a b"),
      **foreign_errors,
    }
  end

  private def foreign_errors
    {
      "RecvError" => Receiver::RecvError.new,
      "TryRecvError::Empty" => Receiver::TryRecvError::Empty.new,
      "TryRecvError::Disconnected" => Receiver::TryRecvError::Disconnected.new,
      "RecvTimeoutError::Timeout" => Receiver::RecvTimeoutError::Timeout.new,
      "RecvTimeoutError::Disconnected" => Receiver::RecvTimeoutError::Disconnected.new,
      "UnrecognizedCodeError" => Ferro::GlobalHotkey::Hotkey::UnrecognizedCodeError.new,
    }
  end

  private def bases
    [Error, Parse, Receiver::TryRecvError, Receiver::RecvTimeoutError]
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

  def test_description_is_the_same_for_an_error_made_by_hand
    bases.each { |klass| assert_equal DESCRIPTION, quietly { klass.new("by hand").description }, klass }
  end

  def test_description_answers_a_new_string_that_is_the_callers_own
    error = Error::FailedToRegister.new("F24")
    first = quietly { error.description }

    refute_same first, quietly { error.description }
    refute_predicate first, :frozen?
  end

  def test_description_works_on_a_frozen_error
    assert_equal DESCRIPTION, quietly { Error::FailedToRegister.new("F24").freeze.description }
  end

  def test_source_answers_nil_where_the_impl_keeps_the_default
    errors.each { |name, error| assert_nil error.source, name }
    bases.each { |klass| assert_nil klass.new("by hand").source, klass }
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
    [*bases, Receiver::RecvError, Ferro::GlobalHotkey::Hotkey::UnrecognizedCodeError].each do |klass|
      assert_equal Exception, klass.instance_method(:cause).owner
    end
    errors.each_value { |error| assert_equal Exception, error.method(:cause).owner }
  end

  def test_cause_is_the_error_being_handled
    handled = IOError.new("the first")
    error = begin
      begin
        raise handled
      rescue IOError
        raise Error::FailedToWatchMediaKeyEvent
      end
    rescue Error => raised
      raised
    end

    assert_same handled, error.cause
  end

  class SubError < Error::FailedToRegister
  end

  def test_a_subclass_is_warned_by_its_own_name_and_answers_its_variants_text
    assert_deprecated(/warning: TestStdError::SubError#description is deprecated/) do
      assert_equal DESCRIPTION, SubError.new("F24").description
    end
  end
end
