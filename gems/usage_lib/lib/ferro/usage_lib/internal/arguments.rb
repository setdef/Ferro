# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT
#++

module Ferro
  module UsageLib
    module Arguments # :nodoc:
      def self.string(value)
        string = String.try_convert(value)
        raise TypeError, "no implicit conversion of #{value.class} into String" unless string

        utf8 = string.encode(Encoding::UTF_8)
        raise EncodingError, "invalid byte sequence in #{string.encoding}" unless utf8.valid_encoding?

        utf8
      end

      def self.freeze_string(string)
        # Kernel#freeze, which String#freeze is not: Ruby 4.0 on Windows,
        # where a C long is 32 bits, raises ArgumentError in String#freeze of
        # a String of 2**31 - 1 bytes, its longest, because it resizes the
        # buffer.
        Kernel.instance_method(:freeze).bind_call(string)
      end

      def self.frozen_string(value)
        Arguments.freeze_string(Arguments.string(value))
      end

      def self.binary(bytes)
        # Ruby 4.0 on Windows ends the process in String#b of a String of
        # 2**31 - 1 bytes, where the copy needs a buffer one byte longer than
        # a long holds; String.new with an encoding copies the same bytes
        # without it.
        String.new(bytes, encoding: Encoding::BINARY)
      end

      def self.path(value)
        File.path(value)
      end

      def self.env(value)
        hash = Hash.try_convert(value)
        raise TypeError, "no implicit conversion of #{value.class} into Hash" unless hash

        hash.to_h { |key, entry| [Arguments.string(key), Arguments.string(entry)] }
      end

      def self.array(value)
        array = Array.try_convert(value)
        raise TypeError, "no implicit conversion of #{value.class} into Array" unless array

        array
      end

      def self.strings(value)
        array = Array.try_convert(value)
        raise TypeError, "no implicit conversion of #{value.class} into Array" unless array

        array.map { |entry| Arguments.string(entry) }
      end

      def self.boolean(value)
        raise TypeError, "wrong argument type #{value.class} (expected true or false)" unless [true, false].include?(value)

        value
      end

      USIZE_MAX = (2 ** 64) - 1

      def self.char(value)
        text = Arguments.string(value)
        raise TypeError, "#{text.inspect} is not one character, as a char is" unless text.length == 1

        text
      end

      def self.usize(value)
        number = Integer.try_convert(value)
        raise TypeError, "no implicit conversion of #{value.class} into Integer" unless number
        raise RangeError, "integer #{number} too small to convert to 'usize'" if number.negative?
        raise RangeError, "integer #{number} too big to convert to 'usize'" if number > USIZE_MAX

        number
      end

      def self.settle(answer)
        tag, value, *failure = answer
        return _ = value if tag == :ok

        raise Arguments.failure(_ = [value, *failure])
      end

      def self.failure(parts)
        path, message, debug, fields = parts
        return Error.new(message) if path == "Error"
        return ArgumentError.new(message) if path == "ArgumentError"

        klass = path.split("::").reduce(UsageLib) { |namespace, name| namespace.const_get(name, false) }
        klass.__send__(:from_native, message, debug, fields)
      end

      def self.path_of(klass)
        String(klass.name).delete_prefix("Ferro::UsageLib::")
      end

      def self.gem_class(object)
        klass = object.class
        klass = (_ = klass).superclass until String(klass.name).start_with?("Ferro::UsageLib::")
        klass
      end
    end
  end
end
