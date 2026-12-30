# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0
#++

require_relative "internal/variants"

module Ferro
  module Tao
    module MouseButton
      require_relative "internal/mouse_button/value"

      Left = Value.__send__(:new, :Left)

      Right = Value.__send__(:new, :Right)

      Middle = Value.__send__(:new, :Middle)

      class Other
        include Variants::Fields
        include MouseButton

        def initialize(button)
          unless button.is_a?(Integer)
            named = [nil, true, false].include?(button) ? button.inspect : button.class
            raise TypeError, "no implicit conversion of #{named} into Integer"
          end

          hold([Native.u16(button)])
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

        def eql?(other)
          self == other
        end

        def hash
          [Other, @fields].hash
        end

        def debug
          "Other(#{@fields.first})"
        end
      end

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

      def self.from_native(raw) # :nodoc:
        case raw
        in :Left then Left
        in :Right then Right
        in :Middle then Middle
        in [:Other, Integer => button] then Other.new(button)
        else raise ArgumentError, "no MouseButton variant #{raw}"
        end
      end

      def self.to_native(button) # :nodoc:
        case button
        when Value then [button.__send__(:name)]
        when Other then [:Other, *button.deconstruct]
        else raise Variants.refusal(button, self)
        end
      end
      private_class_method :from_native, :to_native
    end
  end
end
