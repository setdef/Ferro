# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0
#++

module Ferro
  module Tao
    module Dpi
      module Shared # :nodoc:
        def self.define(target, source)
          names = source.public_instance_methods(false)
          names += [:initialize] if source.private_instance_methods(false).include?(:initialize)
          names.each { |name| target.__send__(:define_method, name, source.instance_method(name)) }
        end
      end

      module Record # :nodoc:
        INTEGERS = (-(2 ** 31))..((2 ** 32) - 1)

        CLAMP_REFUSAL = "assertion failed: min <= max"

        ORD = %i[max min clamp].freeze

        def self.included(struct)
          super
          Shared.define(struct, Public)
        end

        def self.pair(value)
          raise TypeError, "wrong argument type #{value.class} (expected Array)" unless value.is_a?(Array)
          raise ArgumentError, "wrong number of items (#{value.length} for 2)" unless value.length == 2

          checked = check([value[0], value[1]])
          [checked.fetch(0), checked.fetch(1)]
        end

        def self.check(values)
          kind = values.first.class
          values.map do |value|
            unless value.is_a?(Integer) || value.is_a?(Float)
              raise TypeError, "wrong argument type #{value.class} (expected Integer or Float)"
            end
            raise TypeError, "wrong argument type #{value.class} (expected #{kind}, as each field is)" unless value.is_a?(kind)

            check_range(value) if value.is_a?(Integer)
            value
          end
        end

        def self.check_range(value)
          return if INTEGERS.cover?(value)

          raise RangeError, "integer #{value} too small to convert to 'i32'" if value.negative?

          raise RangeError, "integer #{value} too big to convert to 'u32'"
        end
        private_class_method :check_range

        def self.base(struct)
          struct.ancestors.find { |ancestor| ancestor.name.to_s.match?(/\AFerro::Tao::Dpi::(Logical|Physical)\w+\z/) } || struct
        end

        def self.kind(struct)
          base(struct).name.to_s.split("::").last.to_s.to_sym
        end

        module Public # :nodoc:
          def ==(other)
            # Element by element: Array#== takes an element for equal to
            # itself, and Rust's NaN equals nothing.
            case other
            when Record then same_type?(other) && pixels.zip(other.pixels).all? { |mine, theirs| mine == theirs }
            else false
            end
          end

          def eql?(other)
            return equal?(other) unless integral?

            case other
            when Record then same_type?(other) && pixels.eql?(other.pixels)
            else false
            end
          end

          def hash
            integral? ? [Record, Record.kind(self.class), pixels].hash : __id__.hash
          end

          def <=>(other)
            case other
            when Record then lexical_order(other) if same_type?(other)
            end
          end

          def <(other)
            compared(other) == -1
          end

          def <=(other)
            [-1, 0].include?(compared(other))
          end

          def >(other)
            compared(other) == 1
          end

          def >=(other)
            [0, 1].include?(compared(other))
          end

          def max(other)
            ord(:max, other)
            ((self <=> other) == 1) ? self : other
          end

          def min(other)
            ord(:min, other)
            ((self <=> other) == 1) ? other : self
          end

          def clamp(min, max)
            ord(:clamp, min)
            ord(:clamp, max)
            raise ArgumentError, CLAMP_REFUSAL if (min <=> max) == 1
            return min if (self <=> min) == -1
            return max if (self <=> max) == 1

            self
          end

          def respond_to?(name, include_all = false)
            return false if ORD.include?(name.to_sym) && !integral?

            super
          end

          def cast(pixel)
            Record.base(self.class).__send__(:new, *Native.dpi_cast(Record.kind(self.class), floats, pixel))
          end

          def debug
            Native.dpi_debug(Record.kind(self.class), pixels, integral?)
          end
        end

        private def initialize(**fields)
          Record.check(fields.values)
          super
        end

        protected def pixels
          __send__(:deconstruct_keys, nil).values
        end

        protected def integral?
          pixels.first.is_a?(Integer)
        end

        private def same_type?(other)
          other.instance_of?(self.class) && other.integral? == integral?
        end

        private def lexical_order(other)
          theirs = other.pixels
          pixels.each_with_index do |mine, index|
            order = mine <=> theirs.fetch(index)
            return order unless order&.zero?
          end
          0
        end

        private def compared(other)
          raise ArgumentError, "comparison of #{self.class} with #{other.inspect} failed" unless other.is_a?(Record) && same_type?(other)

          self <=> other
        end

        private def ord(method, other)
          raise NoMethodError.new("undefined method '#{method}' for an instance of #{self.class}", method.to_s) unless integral?
          return if other.is_a?(Record) && same_type?(other)

          raise TypeError, "wrong argument type #{other.class} (expected #{self.class} with Integer fields)"
        end

        private def floats
          pixels.map(&:to_f)
        end

        private def scaled(pixel, scale_factor)
          Native.dpi_convert(Record.kind(self.class), floats, pixel, scale_factor)
        end
      end

      module Unit # :nodoc:
        def self.included(unit)
          super
          Shared.define(unit, Public)
        end

        module Public # :nodoc:
          def initialize(value)
            @value = Record.check([value]).first
            freeze
          end

          def deconstruct
            [@value]
          end

          def to_a
            [@value]
          end

          def to_i(pixel)
            integer = Pixel.from_f64(pixel, @value.to_f)
            raise ArgumentError, "#{pixel.inspect} is no integer Pixel type" unless integer.is_a?(Integer)

            integer
          end

          def to_f(pixel)
            float = Pixel.from_f64(pixel, @value.to_f)
            raise ArgumentError, "#{pixel.inspect} is no floating-point Pixel type" unless float.is_a?(Float)

            float
          end

          def dup
            self
          end

          def clone(freeze: nil)
            raise ArgumentError, "can't unfreeze #{self.class}" if freeze == false

            self
          end
        end

        protected def pixels
          [@value]
        end
      end

      module Either # :nodoc:
        def self.included(enum)
          super
          Shared.define(enum.singleton_class, Singleton)
        end

        module Singleton # :nodoc:
          def new(value)
            physical = const_get(:Physical, false)
            logical = const_get(:Logical, false)
            [physical, logical].each do |variant|
              struct, pixel = variant.__send__(:held)
              return variant.new(value.__send__(:cast, pixel)) if value.is_a?(struct)
            end
            raise TypeError, "wrong argument type #{value.class} (expected #{physical.__send__(:held).first} or " \
              "#{logical.__send__(:held).first})"
          end
        end

        module Variant # :nodoc:
          def self.included(variant)
            super
            variant.extend(ClassMethods)
            Shared.define(variant, Public)
            Shared.define(variant.singleton_class, Singleton)
          end

          module Singleton # :nodoc:
            def new(value)
              variant = allocate
              variant.__send__(:initialize, value)
              variant
            end
          end

          module ClassMethods # :nodoc:
            private def holds(struct, pixel)
              @held = [struct, pixel].freeze
            end

            private def held
              @held
            end
          end

          module Public # :nodoc:
            def initialize(value)
              struct, pixel = self.class.__send__(:held)
              raise TypeError, "wrong argument type #{value.class} (expected #{struct})" unless value.is_a?(struct)

              integral = value.__send__(:integral?)
              unless (pixel == :f64) ? !integral : integral && value == value.__send__(:cast, pixel)
                raise TypeError, "wrong argument type #{value.class} of #{value.__send__(:debug)} (expected #{struct}<#{pixel}>)"
              end

              @value = value
              freeze
            end

            def deconstruct
              [@value]
            end

            def to_a
              [@value]
            end

            def ==(other)
              other.class == self.class && other.__send__(:deconstruct).first == @value
            end

            def to_logical(pixel, scale_factor)
              physical? ? @value.__send__(:to_logical, pixel, scale_factor) : @value.cast(pixel)
            end

            def to_physical(pixel, scale_factor)
              physical? ? @value.cast(pixel) : @value.__send__(:to_physical, pixel, scale_factor)
            end

            def debug
              "#{physical? ? 'Physical' : 'Logical'}(#{@value.debug})"
            end

            def dup
              self
            end

            def clone(freeze: nil)
              raise ArgumentError, "can't unfreeze #{self.class}" if freeze == false

              self
            end
          end

          private def physical?
            self.class.__send__(:held).first.name.to_s.include?("::Physical")
          end
        end
      end
      private_constant :Shared, :Record, :Unit, :Either
    end
  end
end
