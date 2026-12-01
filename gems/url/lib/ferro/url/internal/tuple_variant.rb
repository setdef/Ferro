# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

module Ferro
  module Url
    module TupleVariant # :nodoc:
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
