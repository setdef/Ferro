# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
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
          sink << pieces.join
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
        (out.encoding == Encoding::BINARY) ? out.append_as_bytes(text) : out << text
      end
    end
  end
end
