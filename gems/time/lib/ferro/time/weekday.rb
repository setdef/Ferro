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
    # SPDX-SnippetComment: Weekday, its methods, and their docs from time 0.3.55
    #   src/weekday.rs
    #++

    class Weekday
      private_class_method :new

      def self.from_str(text)
        Arguments.weekday_of(Native.weekday_from_str(text))
      end

      def self.iter_from(start)
        Iter::WeekdayIter.new(start)
      end

      def initialize(days_from_monday, name) # :nodoc:
        @days_from_monday = days_from_monday
        @name = name
        freeze
      end

      def previous
        Arguments.weekday_of(Native.weekday_step(@days_from_monday, :previous, 0))
      end

      def next
        Arguments.weekday_of(Native.weekday_step(@days_from_monday, :next, 0))
      end

      def nth_next(n)
        Arguments.weekday_of(Native.weekday_step(@days_from_monday, :nth_next, n))
      end

      def nth_prev(n)
        Arguments.weekday_of(Native.weekday_step(@days_from_monday, :nth_prev, n))
      end

      def number_from_monday
        Native.weekday_number(@days_from_monday, :number_from_monday)
      end

      def number_from_sunday
        Native.weekday_number(@days_from_monday, :number_from_sunday)
      end

      def to_i
        Native.weekday_to_i(@days_from_monday)
      end

      def number_days_from_monday
        Native.weekday_number(@days_from_monday, :number_days_from_monday)
      end

      def number_days_from_sunday
        Native.weekday_number(@days_from_monday, :number_days_from_sunday)
      end

      def to_s
        Native.weekday_display(@days_from_monday)
      end

      def debug
        Native.weekday_debug(@days_from_monday)
      end

      def dup
        self
      end

      def clone(freeze: true)
        raise ArgumentError, "can't unfreeze #{self.class.name}" if freeze == false

        self
      end

      private attr_reader :days_from_monday # :nodoc:

      Monday = new(0, :Monday)
      Tuesday = new(1, :Tuesday)
      Wednesday = new(2, :Wednesday)
      Thursday = new(3, :Thursday)
      Friday = new(4, :Friday)
      Saturday = new(5, :Saturday)
      Sunday = new(6, :Sunday)

      ALL = [Monday, Tuesday, Wednesday, Thursday, Friday, Saturday, Sunday].freeze
      private_constant :ALL
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
