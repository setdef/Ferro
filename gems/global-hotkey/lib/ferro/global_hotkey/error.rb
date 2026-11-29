# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: Apache-2.0 OR MIT
#++

require_relative "tuple_variant"

module Ferro
  module GlobalHotkey
    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: Apache-2.0 OR MIT
    # SPDX-SnippetCopyrightText: 2022-2022 Tauri Programme within The Commons Conservancy
    # SPDX-SnippetComment: Error, its variants, and their Display text from
    #   global-hotkey 0.10.0 src/error.rs:9-25
    #++

    # Registering or unregistering a hotkey failed.
    #
    # A global hotkey asks the operating system for a key combination
    # every program shares. The system can refuse: another program holds
    # it, the key has no code on this platform, or the system call itself
    # fails. A single "it failed" would leave you guessing which.
    #
    # Each of global-hotkey's errors is a subclass, named for its variant,
    # with global-hotkey's message. Rescue the one you can handle, or this
    # class for all of them. A variant that carries a value, such as the
    # hotkey another registration holds, is built from it, as in Rust, and
    # gives it back by position: <tt>in Error::AlreadyRegistered[hotkey]</tt>.
    # Each variant answers +debug+ with global-hotkey's +Debug+ text, which
    # Rust formats; +inspect+ stays Ruby's.
    #
    # A variant a later global-hotkey adds raises this class itself, with
    # global-hotkey's message, until ferro-global-hotkey names it. So does
    # a panic inside global-hotkey, with the message
    # <tt>global-hotkey panicked: ...</tt>, which would otherwise end the
    # Ruby process. This class itself is no variant, so it has no +debug+.
    #
    # Mirrors global-hotkey's +Error+ (<tt>src/error.rs:9-25</tt>).
    #
    # === Examples
    #
    #   begin
    #     manager.register(hotkey)
    #   rescue Ferro::GlobalHotkey::Error::AlreadyRegistered => e
    #     taken, = e.to_a
    #     warn "#{taken} is taken"
    #   rescue Ferro::GlobalHotkey::Error => e
    #     warn "No hotkey: #{e.message}"
    #   end
    class Error < StandardError
      # The operating system refused a call, with its own description,
      # such as Windows' when the hidden window that receives hotkeys
      # could not be made.
      #
      # The variant's field is the +io::Error+ the call failed with, as a
      # Ruby value: on Unix, the +SystemCallError+ (an +Errno+ class) of
      # its OS error code; otherwise an +IOError+ with Rust's text, as
      # ferro-rfd and ferro-url give theirs. global-hotkey's variant is
      # <tt>#[error(transparent)]</tt>, so the error has no cause.
      #
      # Build one from a +SystemCallError+ or an +IOError+, as Rust's
      # <tt>From<io::Error></tt> builds the variant; its message is the
      # +io::Error+'s, which Rust writes from the OS error code when there
      # is one.
      #
      # === Examples
      #
      #   rescue Ferro::GlobalHotkey::Error::OsError => e
      #     warn e.message # => "Access is denied. (os error 5)"
      #     io_error, = e.to_a
      #
      #   Ferro::GlobalHotkey::Error::OsError.new(Errno::EACCES.new).message # => "Permission denied (os error 13)"
      class OsError < Error
        include TupleVariant

        # The OS error code global-hotkey's +io::Error+ had, kept for
        # +debug+, since a Windows +IOError+ does not carry it.
        private attr_writer :raw_os_error

        # Keeps +io_error+, which must be a +SystemCallError+ or an
        # +IOError+, the Ruby values of an +io::Error+.
        private def check(io_error)
          # SystemCallError.=== compares error numbers, so is_a? asks.
          return io_error if io_error.is_a?(SystemCallError)
          return io_error if io_error.is_a?(IOError)

          raise TypeError, "wrong argument type #{io_error.class} (expected SystemCallError or IOError)"
        end

        # The +io::Error+ as the native layer rebuilds it: its OS error
        # code, if it has one, and its text.
        private def native_field
          io_error = @field
          if io_error.is_a?(SystemCallError)
            [@raw_os_error || io_error.errno, io_error.message]
          elsif io_error.is_a?(IOError)
            [@raw_os_error, io_error.message]
          else
            raise TypeError, "wrong argument type #{io_error.class} (expected SystemCallError or IOError)"
          end
        end
      end

      # A hotkey did not parse, the variant's field, one of
      # Hotkey::HotKeyParseError's variants, whose message this error has.
      #
      # global-hotkey never raises it: Hotkey::HotKey.from_str raises the
      # Hotkey::HotKeyParseError itself. The class exists because
      # global-hotkey's +Error+ has the variant, so Ruby code can wrap a
      # parse error as Rust code can.
      #
      # === Example
      #
      #   parse_error = Ferro::GlobalHotkey::Hotkey::HotKeyParseError::UnsupportedKey.new("Nope")
      #   error = Ferro::GlobalHotkey::Error::HotKeyParseError.new(parse_error)
      #   error.debug # => "HotKeyParseError(UnsupportedKey(\"Nope\"))"
      class HotKeyParseError < Error
        include TupleVariant

        # Keeps +parse_error+, which must be one of
        # Hotkey::HotKeyParseError's variants: the class itself stands for
        # no Rust value.
        private def check(parse_error)
          case parse_error
          when Hotkey::HotKeyParseError
            return parse_error unless parse_error.instance_of?(Hotkey::HotKeyParseError)
          end
          raise TypeError, "wrong argument type #{parse_error.class} (expected a subclass of #{Hotkey::HotKeyParseError})"
        end

        # The parse error as the native layer rebuilds it: the path of its
        # class and its String.
        private def native_field
          parse_error = @field
          text, = (_ = parse_error).deconstruct
          [GlobalHotkey.__send__(:variant_path, parse_error), text]
        end
      end

      # The system would not register the hotkey. The message is
      # <tt>Unable to register hotkey: </tt> and the reason, the variant's
      # String field, such as <tt>Unknown scancode for F24</tt> for a key
      # macOS has no code for, <tt>Unable to find keycode for key: F24</tt>
      # for a key the X server's keymap lacks, or, when Carbon refuses for
      # another reason, <tt>RegisterEventHotKey failed for F19 (OSStatus
      # -50)</tt> with Carbon's status (<tt>macos/mod.rs:132-137</tt>).
      #
      # === Example
      #
      #   rescue Ferro::GlobalHotkey::Error::FailedToRegister => e
      #     e.message # => "Unable to register hotkey: Unknown scancode for F24"
      #     e.to_a # => ["Unknown scancode for F24"]
      #
      #   Ferro::GlobalHotkey::Error::FailedToRegister.new("F24").message # => "Unable to register hotkey: F24"
      class FailedToRegister < Error
        include TupleVariant
      end

      # What the two variants that hold a Hotkey::HotKey share: they keep
      # only a Hotkey::HotKey, and hand the native layer its parts.
      module HotKeyField # :nodoc:
        # Keeps +hotkey+, which must be a Hotkey::HotKey.
        private def check(hotkey)
          case hotkey
          when Hotkey::HotKey then hotkey
          else raise TypeError, "wrong argument type #{hotkey.class} (expected #{Hotkey::HotKey})"
          end
        end

        # The hotkey as the native layer rebuilds it: its parts.
        private def native_field
          GlobalHotkey.__send__(:parts, @field)
        end
      end
      private_constant :HotKeyField

      # The system would not unregister the hotkey, the variant's field, a
      # Hotkey::HotKey.
      #
      # === Example
      #
      #   rescue Ferro::GlobalHotkey::Error::FailedToUnRegister => e
      #     hotkey, = e.to_a
      #     warn "#{hotkey} stays registered"
      class FailedToUnRegister < Error
        include TupleVariant
        include HotKeyField
      end

      # Another registration holds the hotkey, the variant's field, a
      # Hotkey::HotKey: this manager's own, or another program's. On macOS
      # global-hotkey registers each hotkey exclusively, so Carbon refuses
      # one another app holds exclusively (<tt>macos/mod.rs:116-131</tt>).
      #
      # === Example
      #
      #   rescue Ferro::GlobalHotkey::Error::AlreadyRegistered => e
      #     hotkey, = e.to_a
      #     warn "#{hotkey} is taken"
      class AlreadyRegistered < Error
        include TupleVariant
        include HotKeyField
      end

      # macOS would not let global-hotkey watch the media keys
      # (+MediaPlayPause+ and the rest), which it reads through an event
      # tap that needs the Accessibility permission.
      #
      # === Example
      #
      #   Ferro::GlobalHotkey::Error::FailedToWatchMediaKeyEvent.new.message
      #   # => "Failed to watch media key event"
      class FailedToWatchMediaKeyEvent < Error
        # Creates the error. Without a +message+, or with +nil+, the
        # message is global-hotkey's.
        #
        # [message] String, the error message.
        #
        # === Example
        #
        #   Ferro::GlobalHotkey::Error::FailedToWatchMediaKeyEvent.new
        def initialize(message = nil)
          super(message || "Failed to watch media key event")
        end

        # global-hotkey's +Debug+ text for this variant, formatted by
        # Rust: its name.
        #
        # === Example
        #
        #   Ferro::GlobalHotkey::Error::FailedToWatchMediaKeyEvent.new.debug # => "FailedToWatchMediaKeyEvent"
        def debug
          Native.error_debug(GlobalHotkey.__send__(:variant_path, self), nil)
        end
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
