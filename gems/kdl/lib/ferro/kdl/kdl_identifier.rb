# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: Apache-2.0
#++

module Ferro
  module Kdl
    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: Apache-2.0
    # SPDX-SnippetCopyrightText: 2020 Kat Marchán
    # SPDX-SnippetComment: KdlIdentifier, its methods, and their docs from
    #   kdl 6.7.1 src/identifier.rs:7-173
    #++

    class KdlIdentifier
      def self.from(value)
        return (value.is_a?(self) ? value : wrap((_ = value).__send__(:native))) if value.is_a?(KdlIdentifier)

        wrap(Native.identifier_from(value))
      end

      def self.parse(text)
        settle(Native.identifier_parse(text))
      end

      def self.from_str(text)
        settle(Native.identifier_from_str(text))
      end

      def self.settle(result)
        return wrap(result) if result.is_a?(Native::Identifier)

        input, fields = result
        raise Arguments.error(input, fields)
      end
      private_class_method :settle, :new, :allocate

      def self.wrap(native) # :nodoc:
        allocate.tap { |instance| instance.instance_variable_set(:@native, native.freeze) }
      end
      private_class_method :wrap

      def value
        Native.identifier_value(native)
      end

      def set_value(value)
        swap(Native.identifier_set_value(native, value))
      end

      def repr
        Native.identifier_repr(native)
      end

      def set_repr(repr)
        swap(Native.identifier_set_repr(native, repr))
      end

      def span
        offset, length = Native.identifier_span(native)
        offset...(offset + length)
      end

      def set_span(span)
        first, second, shape = Arguments.span(span)
        swap(Native.identifier_set_span(native, first, second, shape))
      end

      def len
        Native.identifier_len(native)
      end

      def is_empty
        Native.identifier_is_empty(native)
      end

      def clear_format
        swap(Native.identifier_clear_format(native))
      end

      def autoformat
        swap(Native.identifier_autoformat(native))
      end

      def to_s
        Native.identifier_to_s(native)
      end

      def debug
        Native.identifier_debug(native)
      end

      def ==(other)
        other.is_a?(KdlIdentifier) && Native.identifier_eq(native, other.__send__(:native))
      end

      def eql?(other)
        self == other
      end

      def hash
        Native.identifier_hash(native)
      end

      private attr_reader :native # :nodoc:

      private def swap(native) # :nodoc:
        @native = native.freeze
        nil
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
