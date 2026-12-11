# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

module Ferro
  module Time
    module Unit
      class Value # :nodoc:
        include Comparable

        private_class_method :new

        class << self
          # The constants and the units `[]` makes are the only units.
          undef_method :allocate
        end

        def initialize(place, name, n = 1) # :nodoc:
          @place = place
          @name = name
          @n = n
          freeze
        end

        def [](n)
          n = Ferro::Time::Unit.__send__(:const_n, n)
          return Ferro::Time::Unit.const_get(@name) if n == 1

          Value.__send__(:new, @place, @name, n)
        end

        def <=>(other)
          Ferro::Time::Unit.__send__(:compare, [false, @place, @n], other)
        end

        def max(other)
          Ferro::Time::Unit.__send__(:same_type!, self, other)
          other
        end

        def min(other)
          Ferro::Time::Unit.__send__(:same_type!, self, other)
          self
        end

        def eql?(other)
          other.is_a?(Value) && other.__send__(:place) == @place && other.__send__(:n) == @n
        end

        def hash
          [Value, @place, @n].hash
        end

        def debug
          Native.unit_debug(@name, false)
        end

        def dup
          self
        end

        def clone(freeze: true)
          raise ArgumentError, "can't unfreeze #{self.class.name}" if freeze == false

          self
        end

        private attr_reader :name

        private attr_reader :place # :nodoc:

        private attr_reader :n # :nodoc:

        class One < Value # :nodoc:
          def per(larger)
            Native.unit_per(name, Ferro::Time::Unit.__send__(:name_of, larger, name))
          end

          def per_t(output, larger)
            larger_name = Ferro::Time::Unit.__send__(:name_of, larger, name)
            return Native.unit_per_integer(name, larger_name) if output.equal?(Integer)
            return Native.unit_per_float(name, larger_name) if output.equal?(Float)

            raise TypeError, "`#{larger_name}` is not an integer multiple of `#{name}`"
          end
        end
      end
      private_constant :Value
    end
  end
end
