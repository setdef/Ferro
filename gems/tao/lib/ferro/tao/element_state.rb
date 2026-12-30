# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0
#++

require_relative "internal/variants"

module Ferro
  module Tao
    module ElementState
      require_relative "internal/element_state/value"

      Pressed = Value.__send__(:new, :Pressed)

      Released = Value.__send__(:new, :Released)

      def debug
        @name.to_s
      end

      def dup
        self
      end

      def clone(freeze: nil)
        raise ArgumentError, "can't unfreeze #{self.class}" if freeze == false

        self
      end

      def self.from_native(name) # :nodoc:
        case name
        when :Pressed then Pressed
        when :Released then Released
        else raise ArgumentError, "no ElementState variant #{name}"
        end
      end

      def self.to_native(state) # :nodoc:
        raise Variants.refusal(state, self) unless state.is_a?(Value)

        [state.__send__(:name)]
      end
      private_class_method :from_native, :to_native
    end
  end
end
