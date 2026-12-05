# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: Apache-2.0 OR MIT
#++

require "test_helper"

# The exception classes, and how the native layer's failures become them.
# The Rust tests pin each message and Debug text global-hotkey builds.
class TestErrors < Minitest::Test
  include HotkeySuite

  Error = GlobalHotkey::Error
  Parse = Hotkey::HotKeyParseError

  # global-hotkey 0.11.0's variants (src/error.rs:12-25).
  VARIANTS = %i[
    OsError
    HotKeyParseError
    FailedToRegister
    FailedToUnRegister
    AlreadyRegistered
    FailedToWatchMediaKeyEvent
  ].freeze

  # The variants whose Rust field is a String (src/error.rs:17-18,
  # src/hotkey.rs:38-46), each with its Debug name.
  TEXT_VARIANTS = {
    Error::FailedToRegister => "FailedToRegister",
    Parse::UnsupportedKey => "UnsupportedKey",
    Parse::EmptyToken => "EmptyToken",
    Parse::InvalidFormat => "InvalidFormat",
  }.freeze

  # +platform+ is the system the error came from, which the tests pass in
  # so each runs on every system, as CONTRIBUTING.md's "Quality gates" asks.
  private def settle(result, platform = PLATFORM)
    GlobalHotkey.__send__(:settle, result, platform)
  end

  private def shift_d
    Hotkey::HotKey.new(Hotkey::Modifiers::SHIFT, Hotkey::Code::KeyD)
  end

  def test_every_variant_is_a_class_under_error
    assert_equal VARIANTS.sort, Error.constants(false).sort
    VARIANTS.each { |name| assert_operator Error.const_get(name), :<, Error }
    assert_operator Error, :<, StandardError
  end

  def test_a_failure_raises_the_class_at_its_path_with_its_message
    error = assert_raises(Error::FailedToRegister) do
      settle([:error, "Error::FailedToRegister", "Unable to register hotkey: x", [:text, "x"]])
    end
    assert_equal "Unable to register hotkey: x", error.message
    assert_equal ["x"], error.to_a
    assert_raises(Error) { settle([:error, "Error", "global-hotkey panicked: boom", nil]) }
    assert_equal 7, settle([:ok, 7])
  end

  # A tuple variant's field is positional, as Rust leaves it
  # (docs/contributors/design/translation.md): deconstruct and to_a, so
  # an array pattern reads as Rust's does, and no reader the crate does
  # not name.
  def test_a_failure_with_a_hotkey_carries_it_by_position
    error = assert_raises(Error::AlreadyRegistered) do
      settle([:error, "Error::AlreadyRegistered", "HotKey already registered", [:hotkey, [0x200, "KeyD", false, shift_d.id]]])
    end

    assert_equal [shift_d], error.deconstruct
    assert_equal [shift_d], error.to_a
    matched = case error
              in Error::AlreadyRegistered[hotkey] then hotkey
    end
    assert_equal shift_d, matched
    refute_respond_to error, :hotkey
  end

  # A variant is built from its field alone, as Rust's is, and its message
  # is the crate's Display for that value (src/error.rs:17-22).
  def test_a_variant_is_built_from_its_field_with_the_crates_message
    debug = "HotKey { mods: Modifiers(SHIFT), key: KeyD, repeat: false, id: 33554454 }"

    assert_equal "Unable to register hotkey: F24", Error::FailedToRegister.new("F24").message
    assert_equal "HotKey already registered: #{debug}", Error::AlreadyRegistered.new(shift_d).message
    assert_equal "Failed to unregister hotkey: #{debug}", Error::FailedToUnRegister.new(shift_d).message
    assert_equal "Found empty token while parsing hotkey: a++b", Parse::EmptyToken.new("a++b").message
    assert_equal [shift_d], Error::AlreadyRegistered.new(shift_d).to_a
  end

  # raise passes its argument to new, so the argument is the field.
  def test_raising_a_variant_with_an_argument_makes_it_the_field
    error = assert_raises(Error::FailedToRegister) { raise Error::FailedToRegister, "F24" }

    assert_equal ["F24"], error.to_a
    assert_equal "Unable to register hotkey: F24", error.message
  end

  # Rust's type checker refuses a field of the wrong type where the
  # variant is built, so new does, and a variant has no value without one.
  def test_a_variant_refuses_a_field_of_the_wrong_type_or_none
    assert_raises(TypeError) { Error::FailedToRegister.new(24) }
    assert_raises(TypeError) { Parse::UnsupportedKey.new(nil) }
    assert_raises(TypeError) { Error::AlreadyRegistered.new("ctrl+F19") }
    assert_raises(TypeError) { Error::FailedToUnRegister.new(nil) }
    assert_raises(TypeError) { Error::HotKeyParseError.new("Nope") }
    assert_raises(TypeError) { Error::HotKeyParseError.new(Parse.new("bare")) }
    assert_raises(TypeError) { Error::OsError.new("denied") }
    assert_raises(ArgumentError) { Error::FailedToRegister.new }
    assert_raises(ArgumentError) { Error::OsError.new }
  end

  # A String field takes what converts to a String implicitly, as magnus
  # converts a Rust String, and keeps it frozen.
  def test_a_text_field_converts_implicitly_and_is_kept_frozen
    reason = Object.new
    def reason.to_str = "F24"
    text = +"F19"

    assert_equal ["F24"], Error::FailedToRegister.new(reason).to_a
    field, = Error::FailedToRegister.new(text).to_a
    assert_predicate field, :frozen?
    refute_predicate text, :frozen?
  end

  def test_every_text_variant_carries_its_string_and_its_debug
    TEXT_VARIANTS.each do |error_class, name|
      error = error_class.new("a \"part\"")

      assert_equal ["a \"part\""], error.deconstruct, name
      assert_includes error.message, "a \"part\"", name
      assert_equal "#{name}(\"a \\\"part\\\"\")", error.debug
      assert_equal "#{name}(\"x\")", Class.new(error_class).new("x").debug
    end
  end

  # 0.11.0's HotKeyParseError holds the parse error (src/error.rs:15-16),
  # and its Display is the parse error's.
  def test_a_failure_with_a_parse_error_carries_it_by_position
    message = "Found empty token while parsing hotkey: a++b"
    error = assert_raises(Error::HotKeyParseError) do
      settle([:error, "Error::HotKeyParseError", message, [:parse, "Hotkey::HotKeyParseError::EmptyToken", "a++b"]])
    end

    parse_error, = error.to_a
    assert_instance_of Parse::EmptyToken, parse_error
    assert_equal ["a++b"], parse_error.to_a
    assert_equal message, error.message
    assert_equal 'HotKeyParseError(EmptyToken("a++b"))', error.debug
  end

  def test_a_parse_error_variant_wraps_a_parse_error
    unsupported = Parse::UnsupportedKey.new("Nope")
    error = Error::HotKeyParseError.new(unsupported)

    assert_equal 'HotKeyParseError(UnsupportedKey("Nope"))', error.debug
    assert_equal unsupported.message, error.message
    assert_same unsupported, error.to_a.first
  end

  def test_the_hotkey_variants_debug_as_global_hotkey_derives
    debug = "HotKey { mods: Modifiers(SHIFT), key: KeyD, repeat: false, id: 33554454 }"

    assert_equal "AlreadyRegistered(#{debug})", Error::AlreadyRegistered.new(shift_d).debug
    assert_equal "FailedToUnRegister(#{debug})", Error::FailedToUnRegister.new(shift_d).debug
  end

  # global-hotkey's OsError holds its io::Error (src/error.rs:13-14). The
  # text Rust writes from a code is the system's own, so the tests match
  # the code Rust appends to it, which is the same everywhere.
  def test_an_os_error_carries_its_io_error_on_unix
    %i[linux macos].each do |platform|
      error = assert_raises(Error::OsError) do
        settle([:error, "Error::OsError", "Permission denied (os error 13)", [:os, 13, "Permission denied (os error 13)"]], platform)
      end

      io_error, = error.to_a
      assert_instance_of Errno::EACCES, io_error, platform
      assert_equal 13, io_error.errno, platform
      assert_match(/\(os error 13\)\z/, error.message, platform)
      assert_nil error.cause
      refute_respond_to error, :io_error
      assert_match(/\AOsError\(Os \{ code: 13, /, error.debug, platform)
    end
  end

  # An OsError built from a SystemCallError takes the io::Error Rust makes
  # from its code, message and all; from an IOError, one with its text.
  def test_an_os_error_is_built_from_an_io_error
    from_errno = Error::OsError.new(Errno::EACCES.new)
    assert_match(/\(os error 13\)\z/, from_errno.message)
    assert_match(/\AOsError\(Os \{ code: 13, /, from_errno.debug)

    from_text = Error::OsError.new(IOError.new("custom"))
    assert_equal "custom", from_text.message
    assert_equal 'OsError(Custom { kind: Other, error: "custom" })', from_text.debug
  end

  # global-hotkey derives From<io::Error> for Error (src/error.rs:13-14),
  # so Rust's Error::from(io_error) answers Error::OsError(io_error).
  def test_from_an_io_error_is_an_os_error_holding_it
    errno = Errno::EACCES.new
    from_errno = Error.from(errno)

    assert_instance_of Error::OsError, from_errno
    assert_same errno, from_errno.to_a.first
    assert_equal Error::OsError.new(errno).message, from_errno.message
    assert_equal Error::OsError.new(errno).debug, from_errno.debug

    io_error = IOError.new("custom")
    from_text = Error.from(io_error)

    assert_instance_of Error::OsError, from_text
    assert_same io_error, from_text.to_a.first
    assert_equal 'OsError(Custom { kind: Other, error: "custom" })', from_text.debug
  end

  def test_from_refuses_what_is_no_io_error
    ["denied", nil, 13, Errno::EACCES].each do |value|
      error = assert_raises(TypeError, value.inspect) { Error.from(value) }
      assert_equal "wrong argument type #{value.class} (expected SystemCallError or IOError)", error.message
    end
  end

  # On Windows the field is an IOError, which keeps no code; settle hands
  # the code to the error, so debug shows the crate's Os error. Deleting
  # that hand-off fails here.
  def test_settle_keeps_a_windows_os_errors_code_for_debug
    error = assert_raises(Error::OsError) do
      settle([:error, "Error::OsError", "Access is denied. (os error 5)", [:os, 5, "Access is denied. (os error 5)"]], :windows)
    end

    assert_instance_of IOError, error.to_a.first
    assert_match(/\(os error 5\)\z/, error.message)
    assert_match(/\AOsError\(Os \{ code: 5, /, error.debug)
  end

  # On Windows, and for an io::Error without a code, the field is an
  # IOError, which keeps no code; debug still shows the error the crate
  # made, from the code the native layer gave.
  def test_an_os_error_without_an_errno_debugs_from_the_crates_code
    error = assert_raises(Error::OsError) do
      settle([:error, "Error::OsError", "custom", [:os, nil, "custom"]])
    end

    io_error, = error.to_a
    assert_instance_of IOError, io_error
    assert_equal "custom", io_error.message
    assert_equal 'OsError(Custom { kind: Other, error: "custom" })', error.debug

    coded = Error::OsError.new(IOError.new("denied"))
    coded.__send__(:raw_os_error=, 13)
    assert_match(/\AOsError\(Os \{ code: 13, /, coded.debug)
  end

  def test_the_media_key_error_has_global_hotkeys_text_and_debug
    error = Error::FailedToWatchMediaKeyEvent.new

    assert_equal "Failed to watch media key event", error.message
    assert_equal "FailedToWatchMediaKeyEvent", error.debug
    refute_respond_to error, :deconstruct
  end

  def test_the_unrecognized_code_error_debugs_as_keyboard_types_derives
    assert_equal "UnrecognizedCodeError", Hotkey::UnrecognizedCodeError.new.debug
  end

  def test_the_base_error_is_no_variant_and_has_no_debug
    refute_respond_to Error.new("x"), :debug
  end

  def test_inspect_stays_rubys
    assert_equal "#<Ferro::GlobalHotkey::Error::FailedToRegister: Unable to register hotkey: F24>",
      Error::FailedToRegister.new("F24").inspect
  end

  def test_receive_errors_follow_crossbeam
    receiver = GlobalHotkey::GlobalHotKeyEventReceiver

    assert_operator receiver::TryRecvError::Empty, :<, receiver::TryRecvError
    assert_operator receiver::TryRecvError::Disconnected, :<, receiver::TryRecvError
    assert_operator receiver::RecvTimeoutError::Timeout, :<, receiver::RecvTimeoutError
    assert_operator receiver::RecvTimeoutError::Disconnected, :<, receiver::RecvTimeoutError
    assert_operator receiver::RecvError, :<, StandardError
  end

  # crossbeam derives Debug for its receive errors (src/err.rs:53-74).
  def test_receive_errors_debug_as_crossbeam_derives
    receiver = GlobalHotkey::GlobalHotKeyEventReceiver

    assert_equal "RecvError", receiver::RecvError.new.debug
    assert_equal "Empty", receiver::TryRecvError::Empty.new.debug
    assert_equal "Disconnected", receiver::TryRecvError::Disconnected.new.debug
    assert_equal "Timeout", receiver::RecvTimeoutError::Timeout.new.debug
    assert_equal "Disconnected", receiver::RecvTimeoutError::Disconnected.new.debug
  end

  # crossbeam derives PartialEq and Eq for its receive errors
  # (src/err.rs:53-74), so one compares as the derive does: by variant,
  # not as Exception#==, which also compares messages and backtraces.
  def test_receive_errors_compare_as_crossbeam_derives
    receiver = GlobalHotkey::GlobalHotKeyEventReceiver
    raised = begin
      receiver::TryRecvError::Empty.new.tap { |error| raise error }
    rescue receiver::TryRecvError::Empty => e
      e
    end

    assert_equal receiver::TryRecvError::Empty.new, raised
    assert_equal receiver::TryRecvError::Empty.new("other text"), receiver::TryRecvError::Empty.new
    refute_equal receiver::TryRecvError::Empty.new, receiver::TryRecvError::Disconnected.new
    refute_equal receiver::TryRecvError::Disconnected.new, receiver::RecvTimeoutError::Disconnected.new
    refute_equal receiver::RecvTimeoutError::Timeout.new, receiver::RecvTimeoutError::Disconnected.new
    assert_equal receiver::RecvError.new, receiver::RecvError.new("other text")
    refute_equal receiver::RecvError.new, StandardError.new(receiver::RecvError.new.message)
  end

  # crossbeam derives Eq but no Hash, and Ruby requires eql? objects to hash
  # alike, so eql? and hash both stay the object's.
  def test_receive_errors_are_eql_and_hash_by_identity
    receiver = GlobalHotkey::GlobalHotKeyEventReceiver
    [
      receiver::RecvError,
      receiver::TryRecvError::Empty,
      receiver::RecvTimeoutError::Timeout,
      receiver::RecvTimeoutError::Disconnected,
    ].each do |klass|
      error = klass.new
      other = klass.new

      refute error.eql?(other)
      refute_equal error.hash, other.hash
      assert error.eql?(error)
      assert_equal error.hash, error.hash
      assert_equal error, other
    end
  end
end
