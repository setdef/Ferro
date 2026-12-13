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
    # SPDX-SnippetComment: Date, its methods, and their docs from time 0.3.55 src/date.rs
    #++

    class Date
      include Comparable

      class << self
        def from_calendar_date(year, month, day)
          Arguments.wrap_as(self, Native.date_from_calendar_date(year, Arguments.month(month), day))
        end

        def from_ordinal_date(year, ordinal)
          Arguments.wrap_as(self, Native.date_from_ordinal_date(year, ordinal))
        end

        def from_iso_week_date(year, week, weekday)
          Arguments.wrap_as(self, Native.date_from_iso_week_date(year, week, Arguments.weekday(weekday)))
        end

        def from_julian_day(julian_day)
          Arguments.wrap_as(self, Native.date_from_julian_day(julian_day))
        end

        def parse(input, description)
          Arguments.wrap_as(self, Native.date_parse(input, Arguments.description(description)))
        end

        def parse_with_defaults(input, description, defaults)
          Arguments.wrap_as(self, Native.date_parse_with_defaults(input, Arguments.description(description), Arguments.parsed(defaults)))
        end

        def try_from(parsed)
          Arguments.wrap_as(self, Native.date_try_from_parsed(Arguments.parsed(parsed)))
        end
      end

      MIN = Native.date_constant(:MIN)

      MAX = Native.date_constant(:MAX)

      def year
        Native.date_int(self, :year)
      end

      def month
        Arguments.month_of(Native.date_int(self, :month))
      end

      def day
        Native.date_int(self, :day)
      end

      def ordinal
        Native.date_int(self, :ordinal)
      end

      def iso_week
        Native.date_int(self, :iso_week)
      end

      def sunday_based_week
        Native.date_int(self, :sunday_based_week)
      end

      def monday_based_week
        Native.date_int(self, :monday_based_week)
      end

      def to_calendar_date
        Arguments.calendar_date(Native.date_ints(self, :to_calendar_date))
      end

      def to_ordinal_date
        Native.date_ints(self, :to_ordinal_date)
      end

      def to_iso_week_date
        Arguments.iso_week_date(Native.date_ints(self, :to_iso_week_date))
      end

      def weekday
        Arguments.weekday_of(Native.date_int(self, :weekday))
      end

      def to_julian_day
        Native.date_int(self, :to_julian_day)
      end

      def next_day
        Native.date_option(self, :next_day)
      end

      def previous_day
        Native.date_option(self, :previous_day)
      end

      def next_occurrence(weekday)
        Native.date_occurrence(self, :next_occurrence, Arguments.weekday(weekday), 1)
      end

      def prev_occurrence(weekday)
        Native.date_occurrence(self, :prev_occurrence, Arguments.weekday(weekday), 1)
      end

      def nth_next_occurrence(weekday, n)
        Native.date_occurrence(self, :nth_next_occurrence, Arguments.weekday(weekday), n)
      end

      def nth_prev_occurrence(weekday, n)
        Native.date_occurrence(self, :nth_prev_occurrence, Arguments.weekday(weekday), n)
      end

      def iter_to(end_date)
        Iter::DateIter.new(self, end_date)
      end

      def checked_add(duration)
        Native.date_arith(self, :checked_add, Arguments.duration(duration))
      end

      def checked_sub(duration)
        Native.date_arith(self, :checked_sub, Arguments.duration(duration))
      end

      def checked_add_std(duration)
        Native.date_std(self, :checked_add_std, Arguments.std_duration(duration))
      end

      def checked_sub_std(duration)
        Native.date_std(self, :checked_sub_std, Arguments.std_duration(duration))
      end

      def saturating_add(duration)
        Native.date_arith(self, :saturating_add, Arguments.duration(duration))
      end

      def saturating_sub(duration)
        Native.date_arith(self, :saturating_sub, Arguments.duration(duration))
      end

      def +(duration)
        return Native.date_std(self, :+, Arguments.std_duration(duration)) if duration.is_a?(Numeric)

        Native.date_arith(self, :+, Arguments.duration(duration))
      end

      def -(other)
        case other
        when SignedDuration then Native.date_arith(self, :-, other)
        when Date then Native.date_difference(self, other)
        when Numeric then Native.date_std(self, :-, Arguments.std_duration(other))
        else raise TypeError, "no implicit conversion of #{other.class} into Ferro::Time::SignedDuration"
        end
      end

      def replace_year(year)
        Native.date_replace(self, :replace_year, year)
      end

      def replace_month(month)
        Native.date_replace(self, :replace_month, Arguments.month(month))
      end

      def replace_day(day)
        Native.date_replace(self, :replace_day, day)
      end

      def replace_ordinal(ordinal)
        Native.date_replace(self, :replace_ordinal, ordinal)
      end

      def midnight
        Native.date_midnight(self)
      end

      def with_time(time)
        Native.date_with_time(self, time)
      end

      def with_hms(hour, minute, second)
        Native.date_with_hms(self, hour, minute, second)
      end

      def with_hms_milli(hour, minute, second, millisecond)
        Native.date_with_hms_milli(self, hour, minute, second, millisecond)
      end

      def with_hms_micro(hour, minute, second, microsecond)
        Native.date_with_hms_micro(self, hour, minute, second, microsecond)
      end

      def with_hms_nano(hour, minute, second, nanosecond)
        Native.date_with_hms_nano(self, hour, minute, second, nanosecond)
      end

      def format(description)
        Arguments.formatted(Native.date_format(self, Arguments.description(description)))
      end

      def format_into(output, description)
        Arguments.sink(output)
        pieces, count, failure = Native.date_format_into(self, Arguments.description(description))
        Arguments.write_into(output, pieces, count, failure)
      end

      def ==(other)
        other.is_a?(Date) && Native.date_eq(self, other)
      end

      def eql?(other)
        other.is_a?(Date) && Native.date_eq(self, other)
      end

      def hash
        Native.date_hash(self)
      end

      def <=>(other)
        Native.date_cmp(self, other) if other.is_a?(Date)
      end

      def max(other)
        Ordering.greater?(self, other, Date) ? self : other
      end

      def min(other)
        Ordering.greater?(self, other, Date) ? other : self
      end

      def to_s
        Native.date_display(self)
      end

      def debug
        Native.date_debug(self)
      end

      def dup
        self
      end

      def clone(freeze: true)
        raise ArgumentError, "can't unfreeze Ferro::Time::Date" if freeze == false

        self
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
