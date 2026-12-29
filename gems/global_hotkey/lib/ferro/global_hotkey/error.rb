# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0 OR MIT
#++

require_relative "internal/tuple_variant"

module Ferro
  module GlobalHotkey
    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: Apache-2.0 OR MIT
    # SPDX-SnippetCopyrightText: 2022-2022 Tauri Programme within The Commons Conservancy
    # SPDX-SnippetComment: Error, its variants, and their Display text from
    #   global-hotkey 0.11.0 src/error.rs:9-25
    #++

    class Error < StandardError
      def description
        warn("#{self.class}#description is deprecated: use the Display impl or to_string()", uplevel: 1, category: :deprecated)
        std_answers.first
      end

      def source
        std_answers[1]
      end

      private def std_answers
        Native.fieldless_std(GlobalHotkey.__send__(:variant_path, self))
      end

      class << self
        def from(io_error)
          OsError.new(io_error)
        end
      end

      class OsError < Error
        include TupleVariant

        class << self
          def from_io_parts(code, text, platform = PLATFORM) # :nodoc:
            # The library calls this for the crate's OsError. On Windows the
            # field is an IOError, which keeps no code, so the error does.
            error = new(GlobalHotkey.__send__(:io_error, code, text, platform))
            error.__send__(:raw_os_error=, code)
            error
          end
          private :from_io_parts
        end

        private attr_writer :raw_os_error # :nodoc:

        private def check(io_error)
          # SystemCallError.=== compares error numbers, so is_a? asks.
          return io_error if io_error.is_a?(SystemCallError)
          return io_error if io_error.is_a?(IOError)

          raise TypeError, "wrong argument type #{io_error.class} (expected SystemCallError or IOError)"
        end

        private def io_parts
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

      class HotKeyParseError < Error
        include TupleVariant

        private def check(parse_error)
          case parse_error
          when Hotkey::HotKeyParseError
            return parse_error unless parse_error.instance_of?(Hotkey::HotKeyParseError)
          end
          raise TypeError, "wrong argument type #{parse_error.class} (expected a subclass of #{Hotkey::HotKeyParseError})"
        end
      end

      class FailedToRegister < Error
        include TupleVariant
      end

      require_relative "internal/error/hot_key_field"

      class FailedToUnRegister < Error
        include TupleVariant
        include HotKeyField
      end

      class AlreadyRegistered < Error
        include TupleVariant
        include HotKeyField
      end

      class FailedToWatchMediaKeyEvent < Error
        def initialize(message = nil)
          super(message || "Failed to watch media key event")
        end

        def debug
          Native.fieldless_debug(GlobalHotkey.__send__(:variant_path, self))
        end
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
