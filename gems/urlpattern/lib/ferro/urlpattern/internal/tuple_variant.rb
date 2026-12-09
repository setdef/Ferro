# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

module Ferro
  module Urlpattern
    module TupleVariant # :nodoc:
      def initialize(*fields)
        @fields = __send__(:check, fields)
        super(__send__(:crate_message, @fields))
      end

      def deconstruct
        @fields
      end

      def to_a
        deconstruct
      end
    end

    private_constant :TupleVariant
  end
end
