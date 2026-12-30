# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0
#++

require_relative "internal/variants"

module Ferro
  module Tao
    module TouchPhase
      require_relative "internal/touch_phase/value"

      Started = Value.__send__(:new, :Started)

      Moved = Value.__send__(:new, :Moved)

      Ended = Value.__send__(:new, :Ended)

      Cancelled = Value.__send__(:new, :Cancelled)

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
        when :Started then Started
        when :Moved then Moved
        when :Ended then Ended
        when :Cancelled then Cancelled
        else raise ArgumentError, "no TouchPhase variant #{name}"
        end
      end

      def self.to_native(phase) # :nodoc:
        raise Variants.refusal(phase, self) unless phase.is_a?(Value)

        [phase.__send__(:name)]
      end
      private_class_method :from_native, :to_native
    end
  end
end
