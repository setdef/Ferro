# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0
#++

module Ferro
  module Tao
    module Variants # :nodoc:
      def self.refusal(value, enum)
        TypeError.new("wrong argument type #{value.class} (expected #{enum})")
      end

      module Unit # :nodoc:
        private def hold(name)
          @name = name
          freeze
        end

        private attr_reader :name # :nodoc:
      end

      module Fields # :nodoc:
        private def hold(fields)
          @fields = fields.freeze
          freeze
        end

        private def initialize_copy(original)
          super
          freeze
        end
      end
    end

    private_constant :Variants
  end
end
