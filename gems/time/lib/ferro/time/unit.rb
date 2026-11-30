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
          # The eight constants are the only units.
          undef_method :allocate
        end

        def initialize(place, name)
          @place = place
          @name = name
          freeze
        end

        def per(larger)
          Native.unit_per(@name, Ferro::Time::Unit.__send__(:name_of, larger, @name))
        end

        def per_t(output, larger)
          name = Ferro::Time::Unit.__send__(:name_of, larger, @name)
          return Native.unit_per_integer(@name, name) if output.equal?(Integer)
          return Native.unit_per_float(@name, name) if output.equal?(Float)

          raise TypeError, "`#{name}` is not an integer multiple of `#{@name}`"
        end

        def <=>(other)
          Ferro::Time::Unit.__send__(:compare, [false, @place], other)
        end

        def debug
          Native.unit_debug(@name, false)
        end

        private attr_reader :name

        private attr_reader :place
      end
      private_constant :Value

      Nanosecond = Value.__send__(:new, 0, :Nanosecond)
      Microsecond = Value.__send__(:new, 1, :Microsecond)
      Millisecond = Value.__send__(:new, 2, :Millisecond)
      Second = Value.__send__(:new, 3, :Second)
      Minute = Value.__send__(:new, 4, :Minute)
      Hour = Value.__send__(:new, 5, :Hour)
      Day = Value.__send__(:new, 6, :Day)
      Week = Value.__send__(:new, 7, :Week)

      class Unit
        include Comparable

        private_class_method :new

        class << self
          # The eight constants are the only variants.
          undef_method :allocate
        end

        def initialize(place, name)
          @place = place
          @name = name
          freeze
        end

        def <=>(other)
          Ferro::Time::Unit.__send__(:compare, [true, @place], other)
        end

        def debug
          Native.unit_debug(@name, true)
        end

        private attr_reader :place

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
          return larger.__send__(:name) if larger.is_a?(Value)

          type = larger.is_a?(Ferro::Time::Unit::Unit) ? "Unit" : larger.class.name
          raise TypeError, "`#{type}` is not an integer multiple of `#{small}`"
        end

        private def compare(side, other)
          right = case other
            when Value then [false, other.__send__(:place)]
            when Ferro::Time::Unit::Unit then [true, other.__send__(:place)]
          end
          Native.unit_cmp(side[0], side[1], right[0], right[1]) if right
        end
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
