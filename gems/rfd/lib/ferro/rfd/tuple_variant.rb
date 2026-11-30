# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT
#++

module Ferro
  module Rfd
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
        hold(*fields)
      end

      private def hold(*fields)
        @fields = fields.map { |field| Rfd.__send__(:string, field) }.freeze
        freeze
      end

      private def initialize_copy(original)
        super
        freeze
      end
    end

    private_constant :TupleVariant
  end
end
