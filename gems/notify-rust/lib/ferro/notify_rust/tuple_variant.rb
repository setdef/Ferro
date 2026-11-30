# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "ferro/notify_rust/ferro_notify_rust"

module Ferro
  module NotifyRust
    module TupleVariant # :nodoc:
      def deconstruct
        @fields
      end

      def to_a
        deconstruct
      end

      def ==(other)
        other.instance_of?(self.class) && (_ = other).deconstruct == deconstruct
      end

      def eql?(other)
        other.instance_of?(self.class) && (_ = other).deconstruct.eql?(deconstruct)
      end

      def hash
        [self.class, *@fields].hash
      end

      def marshal_dump
        @fields
      end

      def marshal_load(fields)
        __send__(:initialize, *fields)
      end

      private def hold(*fields)
        @fields = fields.freeze
        freeze
      end

      private def initialize_copy(original)
        super
        freeze
      end
    end

    module Field # :nodoc:
      def self.string(value)
        NotifyRust.__send__(:string, value)
      end

      def self.bool(value)
        return value if true.equal?(value) || false.equal?(value)

        raise TypeError, "no implicit conversion of #{value.nil? ? 'nil' : value.class} into true or false"
      end

      def self.i32(value)
        Native.i32(value)
      end

      def self.u32(value)
        Native.u32(value)
      end

      def self.of(type, value)
        object = _ = value
        return object if object.is_a?(type)

        raise TypeError, "no implicit conversion of #{object.nil? ? 'nil' : object.class} into #{type}"
      end
    end

    private_constant :TupleVariant, :Field
  end
end
