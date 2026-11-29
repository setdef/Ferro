# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT
#++

module Ferro
  module Usage
    # What every method does with its arguments before the native layer sees
    # them, and with the native layer's answers: Strings to UTF-8, paths through
    # +File.path+, and each tagged answer to its value or its exception
    # (doc/contributors/design/gems/usage-lib.md, "Text and paths" and "How the
    # halves divide the work"). Private to the gem.
    module Arguments # :nodoc:
      # +value+ as a UTF-8 String, as Rust's <tt>&str</tt> holds text.
      # Raises +TypeError+ for anything but a String, and +EncodingError+
      # for a String that is not valid in its encoding or has no UTF-8
      # form.
      def self.string(value)
        string = String.try_convert(value)
        raise TypeError, "no implicit conversion of #{value.class} into String" unless string

        utf8 = string.encode(Encoding::UTF_8)
        raise EncodingError, "invalid byte sequence in #{string.encoding}" unless utf8.valid_encoding?

        utf8
      end

      # +value+'s path, as +File.path+ gives it: a String, or the answer of
      # its +to_path+.
      def self.path(value)
        File.path(value)
      end

      # +value+, a Hash of Strings, as Rust's <tt>HashMap<String, String></tt>.
      def self.env(value)
        hash = Hash.try_convert(value)
        raise TypeError, "no implicit conversion of #{value.class} into Hash" unless hash

        hash.to_h { |key, entry| [Arguments.string(key), Arguments.string(entry)] }
      end

      # An Array of Strings, as Rust's <tt>&[String]</tt>.
      # +value+ as an Array, or +TypeError+ in Ruby's words.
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

      # The largest Integer Rust's +usize+ holds on a 64-bit system.
      USIZE_MAX = (2 ** 64) - 1

      # +value+ as one character, which is what a Rust +char+ is in Ruby:
      # a String of exactly one character, or +TypeError+.
      def self.char(value)
        text = Arguments.string(value)
        raise TypeError, "#{text.inspect} is not one character, as a char is" unless text.length == 1

        text
      end

      # +value+ as an Integer Rust's +usize+ holds, as magnus converts one:
      # anything that answers +to_int+, so not a String; +TypeError+ for the
      # rest, and +RangeError+ for a number below zero or above +usize+'s
      # largest.
      def self.usize(value)
        number = Integer.try_convert(value)
        raise TypeError, "no implicit conversion of #{value.class} into Integer" unless number
        raise RangeError, "integer #{number} too small to convert to 'usize'" if number.negative?
        raise RangeError, "integer #{number} too big to convert to 'usize'" if number > USIZE_MAX

        number
      end

      # The value of a native answer, <tt>[:ok, value]</tt>, or raises the
      # exception of <tt>[:error, path, message, debug, fields]</tt>.
      def self.settle(answer)
        tag, value, *failure = answer
        return _ = value if tag == :ok

        raise Arguments.failure(_ = [value, *failure])
      end

      # The exception of a native failure, <tt>[path, message, debug,
      # fields]</tt>: the class at +path+ under Ferro::Usage, with usage's
      # texts, holding +fields+. A panic inside usage is the base Error,
      # which is no variant and holds no fields.
      def self.failure(parts)
        path, message, debug, fields = parts
        return Error.new(message) if path == "Error"

        klass = path.split("::").reduce(Usage) { |namespace, name| namespace.const_get(name, false) }
        klass.__send__(:from_native, message, debug, fields)
      end

      # The class path of +klass+ under Ferro::Usage, as the native layer
      # names it: <tt>Error::UsageErr::InvalidFlag</tt>.
      def self.path_of(klass)
        String(klass.name).delete_prefix("Ferro::Usage::")
      end
    end
  end
end
