# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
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
        # Where Ruby's String lengths are a 32-bit C long, as on Windows, every
        # copy Ruby makes of a whole String of 2**31 - 1 bytes, its longest,
        # by String#b, String.new on Ruby 4.1, or dup of a subclass, ends the
        # process, so the native layer copies it (binary_copy explains why).
        Native.binary_copy(bytes)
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

      OFFSET_AND_LENGTH = 0
      EXCLUSIVE_RANGE = 1
      INCLUSIVE_RANGE = 2

      def self.span(value)
        # The numbers and the shape of a span, as miette's `impl Into<SourceSpan>`
        # takes one: an Integer is an offset with no length, an Array an offset
        # and a length, and a Range its start and end. The native layer makes
        # miette's SourceSpan from the numbers by the conversion the shape names.
        case value
        when Integer then [usize(value), 0, OFFSET_AND_LENGTH]
        when Array then pair(value)
        when Range then range(value)
        else raise TypeError, "no implicit conversion of #{shown(value)} into SourceSpan"
        end
      end

      def self.pair(value)
        raise ArgumentError, "a span as an Array takes an offset and a length, not #{value.size} items" unless value.size == 2

        offset, length = _ = value
        [usize(offset), usize(length), OFFSET_AND_LENGTH]
      end

      def self.range(value)
        first = _ = value.begin
        last = _ = value.end
        raise TypeError, "a span as a Range has both ends, not #{value}" if first.nil? || last.nil?

        [usize(first), usize(last), value.exclude_end? ? EXCLUSIVE_RANGE : INCLUSIVE_RANGE]
      end

      def self.shown(value)
        object = _ = value
        case object
        when nil, true, false then object.inspect
        else object.class
        end
      end
      private_class_method :pair, :range, :shown

      def self.read_span_error(kind, code, text)
        # `IndexError` for miette's `OutOfBounds`, as for an offset outside a
        # String, and for its `IoError` the class an `io::Error` is elsewhere.
        return ErrorVariant.io_error(code, text) if kind == :io

        IndexError.new(text)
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
