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
    # SPDX-SnippetComment: KdlValue, its variants, their docs, and its methods
    #   from kdl 6.7.1 src/value.rs:3-243
    #++

    module KdlValue
      def self.from(value)
        case value
        when KdlValue then value
        when ::Integer then KdlValue::Integer.new(value)
        when ::Float then KdlValue::Float.new(value)
        when ::String then KdlValue::String.new(value)
        when true, false then KdlValue::Bool.new(value)
        when nil then Null
        else raise TypeError, "no implicit conversion of #{value.class} into Ferro::Kdl::KdlValue"
        end
      end

      def is_string
        parts.first == STRING
      end

      def is_integer
        parts.first == INTEGER
      end

      def is_float
        parts.first == FLOAT
      end

      def is_bool
        parts.first == BOOL
      end

      def is_null
        parts.first == NULL
      end

      def as_string
        _ = field(STRING)
      end

      def as_integer
        _ = field(INTEGER)
      end

      def as_float
        _ = field(FLOAT)
      end

      def as_bool
        _ = field(BOOL)
      end

      def to_s
        Native.value_to_s(parts)
      end

      def debug
        Native.value_debug(parts)
      end

      def ==(other)
        other.is_a?(KdlValue) && Native.value_eq(parts, (_ = other).__send__(:parts))
      end

      def eql?(other)
        self == other
      end

      def hash
        Native.value_hash(parts)
      end

      def <=>(other)
        Native.value_cmp(parts, (_ = other).__send__(:parts)) if other.is_a?(KdlValue)
      end

      def <(other)
        Native.value_lt(parts, comparable(other))
      end

      def <=(other)
        Native.value_le(parts, comparable(other))
      end

      def >(other)
        Native.value_gt(parts, comparable(other))
      end

      def >=(other)
        Native.value_ge(parts, comparable(other))
      end

      STRING = 0
      INTEGER = 1
      FLOAT = 2
      BOOL = 3
      NULL = 4
      private_constant :STRING, :INTEGER, :FLOAT, :BOOL, :NULL

      private def parts
        __send__(:native_parts)
      end

      private def field(tag)
        tag_and_field = parts
        tag_and_field.last if tag_and_field.first == tag
      end

      private def comparable(other)
        object = _ = other
        return (_ = object).__send__(:parts) if object.is_a?(KdlValue)

        shown = case object
        when nil, true, false, ::Numeric, ::Symbol then object.inspect
        else object.class
        end
        raise ArgumentError, "comparison of #{self.class} with #{shown} failed"
      end

      class String
        include TupleVariant
        include KdlValue

        def initialize(value)
          hold(-Native.text(value))
        end

        private def native_parts
          [STRING, (_ = @fields).first]
        end
      end

      class Integer
        include TupleVariant
        include KdlValue

        def initialize(value)
          hold(Native.i128(Arguments.typed(::Integer, value)))
        end

        private def native_parts
          [INTEGER, (_ = @fields).first]
        end
      end

      class Float
        include TupleVariant
        include KdlValue

        def initialize(value)
          hold(Arguments.typed(::Float, value))
        end

        private def native_parts
          [FLOAT, (_ = @fields).first]
        end
      end

      class Bool
        include TupleVariant
        include KdlValue

        def initialize(value)
          hold(Arguments.boolean(value))
        end

        private def native_parts
          [BOOL, (_ = @fields).first]
        end
      end

      require_relative "internal/kdl_value/unit"

      Null = Unit.new
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
