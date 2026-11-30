# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

module Ferro
  module Time
    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: MIT OR Apache-2.0
    # SPDX-SnippetCopyrightText: Jacob Pratt et al.
    # SPDX-SnippetComment: the units of time, per, per_t, Unit, and their
    #   docs from time-core 0.1.9 src/unit.rs, which time 0.3.55 re-exports
    #   as time::unit
    #++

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

      Nanosecond = Value::One.__send__(:new, 0, :Nanosecond)
      Microsecond = Value::One.__send__(:new, 1, :Microsecond)
      Millisecond = Value::One.__send__(:new, 2, :Millisecond)
      Second = Value::One.__send__(:new, 3, :Second)
      Minute = Value::One.__send__(:new, 4, :Minute)
      Hour = Value::One.__send__(:new, 5, :Hour)
      Day = Value::One.__send__(:new, 6, :Day)
      Week = Value::One.__send__(:new, 7, :Week)

      class Unit
        include Comparable

        private_class_method :new

        class << self
          # The constants and the variants `[]` makes are the only variants.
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
          return Unit.const_get(@name) if n == 1

          Unit.__send__(:new, @place, @name, n)
        end

        def <=>(other)
          Ferro::Time::Unit.__send__(:compare, [true, @place, @n], other)
        end

        def eql?(other)
          other.is_a?(Unit) && other.__send__(:place) == @place && other.__send__(:n) == @n
        end

        def hash
          [Unit, @place, @n].hash
        end

        def debug
          Native.unit_debug(@name, true)
        end

        def dup
          self
        end

        def clone(freeze: true)
          raise ArgumentError, "can't unfreeze #{self.class.name}" if freeze == false

          self
        end

        private attr_reader :place # :nodoc:

        private attr_reader :n # :nodoc:

        Nanosecond = new(0, :Nanosecond)
        Microsecond = new(1, :Microsecond)
        Millisecond = new(2, :Millisecond)
        Second = new(3, :Second)
        Minute = new(4, :Minute)
        Hour = new(5, :Hour)
        Day = new(6, :Day)
        Week = new(7, :Week)
      end

      class << self
        private def name_of(larger, small)
          return larger.__send__(:name) if larger.is_a?(Value::One)

          type = case larger
            when Value then "#{larger.__send__(:name)}<#{larger.__send__(:n)}>"
            when Ferro::Time::Unit::Unit then "Unit"
            else larger.class.name
          end
          raise TypeError, "`#{type}` is not an integer multiple of `#{small}`"
        end

        private def compare(side, other)
          right = case other
            when Value then [false, other.__send__(:place), other.__send__(:n)]
            when Ferro::Time::Unit::Unit then [true, other.__send__(:place), other.__send__(:n)]
          end
          return unless right && right[2] == side[2]

          Native.unit_cmp(side[0], side[1], right[0], right[1])
        end

        private def const_n(n)
          raise TypeError, "no implicit conversion of #{n.class} into Integer" unless n.is_a?(Integer)

          Native.unit_n(n)
        end
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
