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

      def self.writer(sink)
        case sink
        when String
          raise FrozenError.new("can't modify frozen String: #{sink.inspect}", receiver: sink) if sink.frozen?

          -> (piece) { append_text(sink, piece) }
        else
          unless (_ = sink).respond_to?(:write)
            raise TypeError, "wrong argument type #{named(_ = sink)} (expected String or an object that answers write)"
          end

          -> (piece) { write_piece(_ = sink, piece) }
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
        # A target with nothing to append is left alone: the callers have
        # checked it for being frozen, and Ruby 4.0 on Windows ends the
        # process in String#<< of one of 2**31 - 1 bytes that another String
        # shares, even when it appends nothing.
        return if text.empty?

        size = target.bytesize + text.bytesize
        refuse_if_too_long(size)
        if size == (2 ** 31) - 1
          join(target, text, bytes:)
        else
          bytes ? target.append_as_bytes(text) : target << text
        end
      end

      def self.join(target, text, bytes:)
        # Ruby 4.0 on Windows, where a C long is 32 bits, ends the process in
        # String#<< and String#append_as_bytes when the result would be
        # 2**31 - 1 bytes, its longest, for a target that another String
        # shares, and for a short one whether it is shared or not
        # (setdef/Ferro#406). String#+ makes that String, and String#replace
        # of a copy of it shares its bytes where replace of the String itself
        # copies them, as ferro-time does. The text of a binary target joins
        # as bytes, which String.new of it copies where String#b ends the
        # process on a String of that length.
        text = String.new(text, encoding: Encoding::BINARY) if bytes
        target.replace((target + text).dup)
      end

      NARROW_LENGTHS = begin
        # A request for a buffer of 2 ** 62 bytes, more than any machine
        # has, raises RangeError at once where lengths are 32 bits, and
        # NoMemoryError where they are wider, and allocates nothing either
        # way, but it runs a garbage collection first where lengths are
        # wider, so it is made once, here, and not for each piece that a
        # String sink takes. (One of 2 ** 31 bytes answers the same, but
        # where lengths are wider it costs 2 GiB that the process keeps
        # until a garbage collection.)
        String.new(capacity: 2 ** 62)
        false
      rescue RangeError
        true
      rescue NoMemoryError
        false
      end
      private_constant :NARROW_LENGTHS

      def self.refuse_if_too_long(size)
        # String#<<, after the check it makes of a String that shares nothing:
        # ArgumentError, with its message, where the result would be longer
        # than this Ruby's Strings, which a result of 2**31 bytes or more is
        # where lengths are 32 bits.
        raise ArgumentError, "string sizes too big" if size >= 2 ** 31 && NARROW_LENGTHS
      end
    end
  end
end
