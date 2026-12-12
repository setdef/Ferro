# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0
#++

module Ferro
  module Tao
    module Dpi
      require_relative "internal/dpi/record"

      def self.validate_scale_factor(scale_factor)
        Native.dpi_validate_scale_factor(scale_factor)
      end

      module Pixel
        def self.from_f64(pixel, value)
          Native.dpi_from_f64(pixel, value)
        end

        def self.cast(pixel, value)
          Native.dpi_from_f64(pixel, Record.check([value]).first.to_f)
        end
      end

      class LogicalUnit
        include Record
        include Unit

        def to_physical(pixel, scale_factor)
          fields = scaled(pixel, scale_factor)
          PhysicalUnit.new(fields.fetch(0))
        end

        def self.from_physical(pixel, physical, scale_factor)
          (physical.is_a?(PhysicalUnit) ? physical : PhysicalUnit.new(physical)).to_logical(pixel, scale_factor)
        end

        def self.default(pixel)
          new(Pixel.from_f64(pixel, 0.0))
        end

        def self.from(pixel, value)
          new(new(value).cast(pixel).to_a.first)
        end
      end

      class PhysicalUnit
        include Record
        include Unit

        def to_logical(pixel, scale_factor)
          fields = scaled(pixel, scale_factor)
          LogicalUnit.new(fields.fetch(0))
        end

        def self.from_logical(pixel, logical, scale_factor)
          (logical.is_a?(LogicalUnit) ? logical : LogicalUnit.new(logical)).to_physical(pixel, scale_factor)
        end

        def self.default(pixel)
          new(Pixel.from_f64(pixel, 0.0))
        end

        def self.from(pixel, value)
          new(new(value).cast(pixel).to_a.first)
        end
      end

      class LogicalUnit
        MAX = new(Float::MAX)

        MIN = new(-Float::MAX)

        ZERO = new(0.0)
      end

      class PhysicalUnit
        MAX = LogicalUnit::MAX

        MIN = LogicalUnit::MIN

        ZERO = LogicalUnit::ZERO
      end

      class LogicalPosition < ::Data.define(:x, :y)
        include Record

        def to_physical(pixel, scale_factor)
          fields = scaled(pixel, scale_factor)
          PhysicalPosition.new(fields.fetch(0), fields.fetch(1))
        end

        def to_a(pixel = nil)
          (pixel ? cast(pixel) : self).__send__(:pixels)
        end

        def self.from_physical(pixel, physical, scale_factor)
          unless physical.is_a?(PhysicalPosition)
            x, y = Record.pair(physical)
            physical = PhysicalPosition.new(x, y)
          end
          physical.to_logical(pixel, scale_factor)
        end

        def self.default(pixel)
          zero = Pixel.from_f64(pixel, 0.0)
          new(zero, zero)
        end

        def self.from(pixel, value)
          x, y = Record.pair(value)
          cast = new(x, y).cast(pixel)
          new(cast.x, cast.y)
        end
      end

      class PhysicalPosition < ::Data.define(:x, :y)
        include Record

        def to_logical(pixel, scale_factor)
          fields = scaled(pixel, scale_factor)
          LogicalPosition.new(fields.fetch(0), fields.fetch(1))
        end

        def to_a(pixel = nil)
          (pixel ? cast(pixel) : self).__send__(:pixels)
        end

        def self.from_logical(pixel, logical, scale_factor)
          unless logical.is_a?(LogicalPosition)
            x, y = Record.pair(logical)
            logical = LogicalPosition.new(x, y)
          end
          logical.to_physical(pixel, scale_factor)
        end

        def self.default(pixel)
          zero = Pixel.from_f64(pixel, 0.0)
          new(zero, zero)
        end

        def self.from(pixel, value)
          x, y = Record.pair(value)
          cast = new(x, y).cast(pixel)
          new(cast.x, cast.y)
        end
      end

      class LogicalSize < ::Data.define(:width, :height)
        include Record

        def to_physical(pixel, scale_factor)
          fields = scaled(pixel, scale_factor)
          PhysicalSize.new(fields.fetch(0), fields.fetch(1))
        end

        def to_a(pixel = nil)
          (pixel ? cast(pixel) : self).__send__(:pixels)
        end

        def self.from_physical(pixel, physical, scale_factor)
          unless physical.is_a?(PhysicalSize)
            x, y = Record.pair(physical)
            physical = PhysicalSize.new(x, y)
          end
          physical.to_logical(pixel, scale_factor)
        end

        def self.default(pixel)
          zero = Pixel.from_f64(pixel, 0.0)
          new(zero, zero)
        end

        def self.from(pixel, value)
          x, y = Record.pair(value)
          cast = new(x, y).cast(pixel)
          new(cast.width, cast.height)
        end
      end

      class PhysicalSize < ::Data.define(:width, :height)
        include Record

        def to_logical(pixel, scale_factor)
          fields = scaled(pixel, scale_factor)
          LogicalSize.new(fields.fetch(0), fields.fetch(1))
        end

        def to_a(pixel = nil)
          (pixel ? cast(pixel) : self).__send__(:pixels)
        end

        def self.from_logical(pixel, logical, scale_factor)
          unless logical.is_a?(LogicalSize)
            x, y = Record.pair(logical)
            logical = LogicalSize.new(x, y)
          end
          logical.to_physical(pixel, scale_factor)
        end

        def self.default(pixel)
          zero = Pixel.from_f64(pixel, 0.0)
          new(zero, zero)
        end

        def self.from(pixel, value)
          x, y = Record.pair(value)
          cast = new(x, y).cast(pixel)
          new(cast.width, cast.height)
        end
      end

      class LogicalInsets < ::Data.define(:top, :left, :bottom, :right)
        include Record

        def to_physical(pixel, scale_factor)
          fields = scaled(pixel, scale_factor)
          PhysicalInsets.new(fields.fetch(0), fields.fetch(1), fields.fetch(2), fields.fetch(3))
        end

        def self.from_physical(pixel, physical, scale_factor)
          raise TypeError, "wrong argument type #{physical.class} (expected PhysicalInsets)" unless physical.is_a?(PhysicalInsets)

          physical.to_logical(pixel, scale_factor)
        end

        def self.default(pixel)
          zero = Pixel.from_f64(pixel, 0.0)
          new(zero, zero, zero, zero)
        end
      end

      class PhysicalInsets < ::Data.define(:top, :left, :bottom, :right)
        include Record

        def to_logical(pixel, scale_factor)
          fields = scaled(pixel, scale_factor)
          LogicalInsets.new(fields.fetch(0), fields.fetch(1), fields.fetch(2), fields.fetch(3))
        end

        def self.from_logical(pixel, logical, scale_factor)
          raise TypeError, "wrong argument type #{logical.class} (expected LogicalInsets)" unless logical.is_a?(LogicalInsets)

          logical.to_physical(pixel, scale_factor)
        end

        def self.default(pixel)
          zero = Pixel.from_f64(pixel, 0.0)
          new(zero, zero, zero, zero)
        end
      end

      class PixelUnit
        include Either

        class Physical < PixelUnit
          include Either::Variant

          holds PhysicalUnit, :i32
        end

        class Logical < PixelUnit
          include Either::Variant

          holds LogicalUnit, :f64
        end

        MAX = Logical.new(LogicalUnit.new(Float::MAX))

        MIN = Logical.new(LogicalUnit.new(-Float::MAX))

        ZERO = Logical.new(LogicalUnit.new(0.0))
      end

      class Position
        include Either

        class Physical < Position
          include Either::Variant

          holds PhysicalPosition, :i32
        end

        class Logical < Position
          include Either::Variant

          holds LogicalPosition, :f64
        end
      end

      class Size
        include Either

        class Physical < Size
          include Either::Variant

          holds PhysicalSize, :u32
        end

        class Logical < Size
          include Either::Variant

          holds LogicalSize, :f64
        end

        def self.clamp(input, min, max, scale_factor)
          width, height = Native.dpi_size_clamp(tagged(input), tagged(min), tagged(max), scale_factor)
          Physical.new(PhysicalSize.new(width, height))
        end

        def self.tagged(size)
          # @type var variant: untyped
          variant = size.is_a?(Size) ? size : new(size)
          name = variant.is_a?(Physical) ? :Physical : :Logical
          [name, variant.__send__(:to_a).first.to_a.map(&:to_f)]
        end
        private_class_method :tagged
      end

      class Insets
        include Either

        class Physical < Insets
          include Either::Variant

          holds PhysicalInsets, :u32
        end

        class Logical < Insets
          include Either::Variant

          holds LogicalInsets, :f64
        end
      end
    end
  end
end
