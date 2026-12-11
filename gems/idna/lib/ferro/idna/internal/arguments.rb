# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

module Ferro
  module Idna
    module Arguments # :nodoc:
      def self.bytes(domain)
        raise TypeError, "no implicit conversion of #{named(domain)} into String" unless domain.is_a?(String)

        domain
      end

      def self.deny_list(list)
        unless list.is_a?(Uts46::AsciiDenyList)
          raise TypeError, "wrong argument type #{named(list)} (expected #{Uts46::AsciiDenyList})"
        end

        list.__send__(:native)
      end

      def self.variant(value, enum)
        raise TypeError, "wrong argument type #{named(value)} (expected #{enum})" unless value.is_a?(enum)

        value.__send__(:name)
      end

      def self.named(value)
        # Ruby's error.c words a value in a TypeError so: nil, true, and false
        # by value, anything else by class.
        [nil, true, false].include?(value) ? value.inspect : value.class
      end

      def self.pair(native)
        text, ok = native
        [text, ok ? nil : Errors.new]
      end

      def self.standard_error(error)
        return if error.is_a?(StandardError)

        raise TypeError, "wrong argument type #{named(error)} (expected StandardError)"
      end

      def self.sink(sink)
        case sink
        when String
          raise FrozenError.new("can't modify frozen String: #{sink.inspect}", receiver: sink) if sink.frozen?
        else
          unless (_ = sink).respond_to?(:write)
            raise TypeError, "wrong argument type #{named(_ = sink)} (expected String or an object that answers write)"
          end
        end
      end

      def self.write_into(sink, pieces)
        case sink
        when String
          append_text(sink, pieces.join)
        else
          pieces.each { |piece| write_piece(sink, piece) }
        end
      end

      def self.write_piece(sink, piece)
        sink.write(piece)
      rescue
        raise Uts46::ProcessingError::SinkError
      end

      def self.append(out, text)
        append_text(out, text, bytes: out.encoding == Encoding::BINARY)
      end

      def self.append_text(target, text, bytes: false)
        # Ruby 4.0 on Windows, where a C long is 32 bits, ends the process in
        # String#<< when the result would be 2**31 - 1 bytes, its longest,
        # for a target that another String shares, and for a short one
        # whether it is shared or not (setdef/Ferro#406). A target with
        # nothing to append is left alone: the callers have checked it for
        # being frozen.
        return if text.empty?

        refuse_if_too_long(target, text)
        bytes ? target.append_as_bytes(text) : target << text
      end

      def self.refuse_if_too_long(target, text)
        # String#<<, after the check it makes of a String that shares nothing:
        # ArgumentError, with its message, where the result would be longer
        # than this Ruby's Strings. Where lengths are 32 bits, Ruby 4.0 on
        # Windows ends the process before it makes that check for a result
        # of 2**31 - 1 bytes, the longest it holds, so a result of that length
        # is refused too. A result of 2**31 - 1 bytes or more is too long only
        # where lengths are 32 bits, which a request for a buffer of 2 ** 62
        # bytes, more than any machine has, shows by raising RangeError at
        # once, where wider lengths raise NoMemoryError, and neither
        # allocates anything. (One of 2 ** 31 bytes answers the same, but
        # where lengths are wider it costs 2 GiB that the process keeps
        # until a garbage collection.)
        return if target.bytesize + text.bytesize < (2 ** 31) - 1

        String.new(capacity: 2 ** 62)
      rescue RangeError
        raise ArgumentError, "string sizes too big"
      rescue NoMemoryError
        nil
      end
    end
  end
end
