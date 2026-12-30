# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0
#++

require_relative "internal/variants"

module Ferro
  module Tao
    module MouseScrollDelta
      class LineDelta
        include Variants::Fields
        include MouseScrollDelta

        def initialize(x, y)
          [x, y].each do |amount|
            raise TypeError, "wrong argument type #{amount.class} (expected Float)" unless amount.is_a?(Float)
          end
          hold([Native.f32(x), Native.f32(y)])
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

        def debug
          x, y = @fields
          Native.line_delta_debug(x, y)
        end
      end

      class PixelDelta
        include Variants::Fields
        include MouseScrollDelta

        def initialize(position)
          unless position.is_a?(Dpi::PhysicalPosition) && position.x.is_a?(Float)
            raise TypeError, "wrong argument type #{position.class} (expected Ferro::Dpi::PhysicalPosition<f64>)"
          end

          hold([position])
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

        def debug
          "PixelDelta(#{@fields.first.debug})"
        end
      end

      def dup
        self
      end

      def clone(freeze: nil)
        raise ArgumentError, "can't unfreeze #{self.class}" if freeze == false

        self
      end

      def self.from_native(raw) # :nodoc:
        name, x, y = raw
        case name
        when :LineDelta then LineDelta.new(x, y)
        when :PixelDelta then PixelDelta.new(Dpi::PhysicalPosition.new(x, y))
        else raise ArgumentError, "no MouseScrollDelta variant #{name}"
        end
      end

      def self.to_native(delta) # :nodoc:
        case delta
        when LineDelta then [:LineDelta, *delta.deconstruct]
        when PixelDelta
          position = delta.deconstruct.first
          [:PixelDelta, position.x, position.y]
        else raise Variants.refusal(delta, self)
        end
      end
      private_class_method :from_native, :to_native
    end
  end
end
