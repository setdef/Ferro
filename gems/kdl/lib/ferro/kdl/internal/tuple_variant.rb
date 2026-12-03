# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: Apache-2.0
#++

module Ferro
  module Kdl
    module TupleVariant # :nodoc:
      def deconstruct
        @fields
      end

      def to_a
        deconstruct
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

    private_constant :TupleVariant
  end
end
