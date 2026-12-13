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
    # SPDX-SnippetComment: PlainDateTime, its methods, and their docs from time 0.3.55 src/plain_date_time.rs
    #++

    class PlainDateTime
      include Comparable

      class << self
        def new(date, time)
          Arguments.wrap_as(self, Native.plain_new(date, time))
        end

        def parse(input, description)
          Arguments.wrap_as(self, Native.plain_parse(input, Arguments.description(description)))
        end

        def parse_with_defaults(input, description, defaults)
          Arguments.wrap_as(self, Native.plain_parse_with_defaults(input, Arguments.description(description), Arguments.parsed(defaults)))
        end

        def try_from(parsed)
          Arguments.wrap_as(self, Native.plain_try_from_parsed(Arguments.parsed(parsed)))
        end
      end

      MIN = Native.plain_constant(:MIN)

      MAX = Native.plain_constant(:MAX)

      def date
        Native.plain_date(self)
      end

      def time
        Native.plain_time(self)
      end

      def year
        Native.plain_int(self, :year)
      end

      def month
        Arguments.month_of(Native.plain_int(self, :month))
      end

      def day
        Native.plain_int(self, :day)
      end

      def ordinal
        Native.plain_int(self, :ordinal)
      end

      def iso_week
        Native.plain_int(self, :iso_week)
      end

      def sunday_based_week
        Native.plain_int(self, :sunday_based_week)
      end

      def monday_based_week
        Native.plain_int(self, :monday_based_week)
      end

      def to_calendar_date
        Arguments.calendar_date(Native.plain_ints(self, :to_calendar_date))
      end

      def to_ordinal_date
        Native.plain_ints(self, :to_ordinal_date)
      end

      def to_iso_week_date
        Arguments.iso_week_date(Native.plain_ints(self, :to_iso_week_date))
      end

      def weekday
        Arguments.weekday_of(Native.plain_int(self, :weekday))
      end

      def to_julian_day
        Native.plain_int(self, :to_julian_day)
      end

      def hour
        Native.plain_int(self, :hour)
      end

      def minute
        Native.plain_int(self, :minute)
      end

      def second
        Native.plain_int(self, :second)
      end

      def millisecond
        Native.plain_int(self, :millisecond)
      end

      def microsecond
        Native.plain_int(self, :microsecond)
      end

      def nanosecond
        Native.plain_int(self, :nanosecond)
      end

      def as_hms
        Native.plain_ints(self, :as_hms)
      end

      def as_hms_milli
        Native.plain_ints(self, :as_hms_milli)
      end

      def as_hms_micro
        Native.plain_ints(self, :as_hms_micro)
      end

      def as_hms_nano
        Native.plain_ints(self, :as_hms_nano)
      end

      def checked_add(duration)
        Native.plain_arith(self, :checked_add, Arguments.duration(duration))
      end

      def checked_sub(duration)
        Native.plain_arith(self, :checked_sub, Arguments.duration(duration))
      end

      def saturating_add(duration)
        Native.plain_arith(self, :saturating_add, Arguments.duration(duration))
      end

      def saturating_sub(duration)
        Native.plain_arith(self, :saturating_sub, Arguments.duration(duration))
      end

      def +(duration)
        return Native.plain_std(self, :+, Arguments.std_duration(duration)) if duration.is_a?(Numeric)

        Native.plain_arith(self, :+, Arguments.duration(duration))
      end

      def assume_offset(offset)
        Native.plain_assume_offset(self, offset)
      end

      def assume_utc
        Native.plain_assume_utc(self)
      end

      def as_utc
        Native.plain_as_utc(self)
      end

      def -(other)
        case other
        when SignedDuration then Native.plain_arith(self, :-, other)
        when PlainDateTime then Native.plain_difference(self, other)
        when Numeric then Native.plain_std(self, :-, Arguments.std_duration(other))
        else raise TypeError, "no implicit conversion of #{other.class} into Ferro::Time::SignedDuration"
        end
      end

      def replace_time(time)
        Native.plain_replace_time(self, time)
      end

      def replace_date(date)
        Native.plain_replace_date(self, date)
      end

      def replace_year(year)
        Native.plain_replace(self, :replace_year, year)
      end

      def replace_month(month)
        Native.plain_replace(self, :replace_month, Arguments.month(month))
      end

      def replace_day(day)
        Native.plain_replace(self, :replace_day, day)
      end

      def replace_ordinal(ordinal)
        Native.plain_replace(self, :replace_ordinal, ordinal)
      end

      def replace_hour(hour)
        Native.plain_replace(self, :replace_hour, hour)
      end

      def replace_minute(minute)
        Native.plain_replace(self, :replace_minute, minute)
      end

      def replace_second(second)
        Native.plain_replace(self, :replace_second, second)
      end

      def replace_millisecond(millisecond)
        Native.plain_replace(self, :replace_millisecond, millisecond)
      end

      def replace_microsecond(microsecond)
        Native.plain_replace(self, :replace_microsecond, microsecond)
      end

      def replace_nanosecond(nanosecond)
        Native.plain_replace(self, :replace_nanosecond, nanosecond)
      end

      def truncate_to_day
        Native.plain_truncate(self, :truncate_to_day)
      end

      def truncate_to_hour
        Native.plain_truncate(self, :truncate_to_hour)
      end

      def truncate_to_minute
        Native.plain_truncate(self, :truncate_to_minute)
      end

      def truncate_to_second
        Native.plain_truncate(self, :truncate_to_second)
      end

      def truncate_to_millisecond
        Native.plain_truncate(self, :truncate_to_millisecond)
      end

      def truncate_to_microsecond
        Native.plain_truncate(self, :truncate_to_microsecond)
      end

      def format(description)
        Arguments.formatted(Native.plain_format(self, Arguments.description(description)))
      end

      def format_into(output, description)
        Arguments.sink(output)
        pieces, count, failure = Native.plain_format_into(self, Arguments.description(description))
        Arguments.write_into(output, pieces, count, failure)
      end

      def ==(other)
        other.is_a?(PlainDateTime) && Native.plain_eq(self, other)
      end

      def eql?(other)
        other.is_a?(PlainDateTime) && Native.plain_eq(self, other)
      end

      def hash
        Native.plain_hash(self)
      end

      def <=>(other)
        Native.plain_cmp(self, other) if other.is_a?(PlainDateTime)
      end

      def max(other)
        Ordering.greater?(self, other, PlainDateTime) ? self : other
      end

      def min(other)
        Ordering.greater?(self, other, PlainDateTime) ? other : self
      end

      def to_s
        Native.plain_display(self)
      end

      def debug
        Native.plain_debug(self)
      end

      def dup
        self
      end

      def clone(freeze: true)
        raise ArgumentError, "can't unfreeze Ferro::Time::PlainDateTime" if freeze == false

        self
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
