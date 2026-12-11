# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0
#++

require_relative "internal/variants"
require_relative "internal/instants"

module Ferro
  module Tao
    module ControlFlow
      I32 = (-(2 ** 31)..((2 ** 31) - 1))
      private_constant :I32

      require_relative "internal/control_flow/value"

      Poll = Value.__send__(:new, :Poll)

      Wait = Value.__send__(:new, :Wait)

      class WaitUntil
        include Variants::Fields
        include ControlFlow

        def initialize(instant)
          hold([Instants.check(instant)])
        end

        def deconstruct
          @fields
        end

        def to_a
          @fields
        end

        def ==(other)
          other.instance_of?(self.class) && other.deconstruct == @fields
        end
      end

      class ExitWithCode
        include Variants::Fields
        include ControlFlow

        def initialize(code)
          raise TypeError, "no implicit conversion of #{code.class} into Integer" unless code.is_a?(Integer)
          raise RangeError, "integer #{code} too #{code.negative? ? 'small' : 'big'} to convert to 'int'" unless I32.cover?(code)

          hold([code])
        end

        def deconstruct
          @fields
        end

        def to_a
          @fields
        end

        def ==(other)
          other.instance_of?(self.class) && other.deconstruct == @fields
        end
      end

      Exit = ExitWithCode.new(0)

      def self.default
        Poll
      end

      def debug
        Native.control_flow_debug(ControlFlow.__send__(:to_native, self))
      end

      def dup
        self
      end

      def clone(freeze: nil)
        raise ArgumentError, "can't unfreeze #{self.class}" if freeze == false

        self
      end

      def self.from_native(raw) # :nodoc:
        name, field = raw
        case name
        when :Poll then Poll
        when :Wait then Wait
        when :WaitUntil then WaitUntil.new(Instants.from_offset(field))
        when :ExitWithCode then ExitWithCode.new(field)
        else raise ArgumentError, "no ControlFlow variant #{name}"
        end
      end

      def self.to_native(flow) # :nodoc:
        case flow
        when Value then [flow.__send__(:name), 0]
        when WaitUntil then [:WaitUntil, Instants.offset(flow.deconstruct.first)]
        when ExitWithCode then [:ExitWithCode, flow.deconstruct.first]
        else raise TypeError, "wrong argument type #{flow.class} (expected Ferro::Tao::ControlFlow)"
        end
      end
      private_class_method :from_native, :to_native
    end
  end
end
