# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

module Ferro
  module Time
    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: MIT OR Apache-2.0
    # SPDX-SnippetCopyrightText: Jacob Pratt et al.
    # SPDX-SnippetComment: Month, its methods, and their docs from time 0.3.55
    #   src/month.rs
    #++

    class Month
      include Comparable

      private_class_method :new

      class << self
        def from_str(text)
          Arguments.month_of(Native.month_from_str(text))
        end

        def try_from(value)
          Arguments.month_of(Native.month_try_from(value))
        end

        def iter_from(start)
          Iter::MonthIter.new(start)
        end
      end

      def initialize(number, name) # :nodoc:
        @number = number
        @name = name
        freeze
      end

      def length(year)
        Native.month_length(@number, year)
      end

      def previous
        Arguments.month_of(Native.month_step(@number, :previous, 0))
      end

      def next
        Arguments.month_of(Native.month_step(@number, :next, 0))
      end

      def nth_next(n)
        Arguments.month_of(Native.month_step(@number, :nth_next, n))
      end

      def nth_prev(n)
        Arguments.month_of(Native.month_step(@number, :nth_prev, n))
      end

      def to_i
        @number
      end

      def <=>(other)
        @number <=> other.to_i if other.is_a?(Month)
      end

      def max(other)
        Ordering.greater?(self, other, Month) ? self : other
      end

      def min(other)
        Ordering.greater?(self, other, Month) ? other : self
      end

      def to_s
        Native.month_display(@number)
      end

      def debug
        Native.month_debug(@number)
      end

      def dup
        self
      end

      def clone(freeze: true)
        raise ArgumentError, "can't unfreeze #{self.class.name}" if freeze == false

        self
      end

      January = new(1, :January)
      February = new(2, :February)
      March = new(3, :March)
      April = new(4, :April)
      May = new(5, :May)
      June = new(6, :June)
      July = new(7, :July)
      August = new(8, :August)
      September = new(9, :September)
      October = new(10, :October)
      November = new(11, :November)
      December = new(12, :December)

      ALL = [January, February, March, April, May, June, July, August, September, October, November, December].freeze
      private_constant :ALL
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
