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
    # SPDX-SnippetComment: Timestamp, its methods, and their docs from time 0.3.55 src/timestamp.rs and src/interop
    #++

    class Timestamp
      include Comparable

      class << self
        def now
          Arguments.wrap_as(self, Native.timestamp_now)
        end

        def new(seconds, nanoseconds)
          Arguments.wrap_as(self, Native.timestamp_new(seconds, nanoseconds))
        end

        def from_seconds(seconds)
          Arguments.wrap_as(self, Native.timestamp_from_seconds(seconds))
        end

        def from_milliseconds(milliseconds)
          Arguments.wrap_as(self, Native.timestamp_from_milliseconds(milliseconds))
        end

        def from_microseconds(microseconds)
          Arguments.wrap_as(self, Native.timestamp_from_microseconds(microseconds))
        end

        def from_nanoseconds(nanoseconds)
          Arguments.wrap_as(self, Native.timestamp_from_nanoseconds(nanoseconds))
        end

        def from(value)
          case value
          when UtcDateTime then Arguments.wrap_as(self, Native.timestamp_from_utc(value))
          when OffsetDateTime then Arguments.wrap_as(self, Native.timestamp_from_offset_date_time(value))
          when ::Time
            seconds, nanoseconds = Arguments.system_time(value)
            Arguments.wrap_as(self, Native.timestamp_from_system_time(seconds, nanoseconds))
          else raise TypeError, "no implicit conversion of #{value.class} into Ferro::Time::Timestamp"
          end
        end

        def parse(input, description)
          Arguments.wrap_as(self, Native.timestamp_parse(input, Arguments.description(description)))
        end

        def parse_with_defaults(input, description, defaults)
          Arguments.wrap_as(self, Native.timestamp_parse_with_defaults(input, Arguments.description(description), Arguments.parsed(defaults)))
        end

        def try_from(parsed)
          Arguments.wrap_as(self, Native.timestamp_try_from_parsed(Arguments.parsed(parsed)))
        end
      end

      UNIX_EPOCH = Native.timestamp_constant(:UNIX_EPOCH)

      MIN = Native.timestamp_constant(:MIN)

      MAX = Native.timestamp_constant(:MAX)

      def to_offset(offset)
        Native.timestamp_to_offset(self, :to_offset, offset)
      end

      def checked_to_offset(offset)
        Native.timestamp_to_offset(self, :checked_to_offset, offset)
      end

      def to_utc
        Native.timestamp_to_utc(self)
      end

      def date
        Native.timestamp_date(self)
      end

      def time
        Native.timestamp_time(self)
      end

      def as_seconds
        Native.timestamp_int(self, :as_seconds)
      end

      def as_milliseconds
        Native.timestamp_int(self, :as_milliseconds)
      end

      def as_microseconds
        Native.timestamp_int(self, :as_microseconds)
      end

      def as_nanoseconds
        Native.timestamp_int(self, :as_nanoseconds)
      end

      def year
        Native.timestamp_int(self, :year)
      end

      def month
        Arguments.month_of(Native.timestamp_int(self, :month))
      end

      def day
        Native.timestamp_int(self, :day)
      end

      def ordinal
        Native.timestamp_int(self, :ordinal)
      end

      def iso_week
        Native.timestamp_int(self, :iso_week)
      end

      def sunday_based_week
        Native.timestamp_int(self, :sunday_based_week)
      end

      def monday_based_week
        Native.timestamp_int(self, :monday_based_week)
      end

      def to_calendar_date
        Arguments.calendar_date(Native.timestamp_ints(self, :to_calendar_date))
      end

      def to_ordinal_date
        Native.timestamp_ints(self, :to_ordinal_date)
      end

      def to_iso_week_date
        Arguments.iso_week_date(Native.timestamp_ints(self, :to_iso_week_date))
      end

      def weekday
        Arguments.weekday_of(Native.timestamp_int(self, :weekday))
      end

      def to_julian_day
        Native.timestamp_int(self, :to_julian_day)
      end

      def as_hms
        Native.timestamp_ints(self, :as_hms)
      end

      def as_hms_milli
        Native.timestamp_ints(self, :as_hms_milli)
      end

      def as_hms_micro
        Native.timestamp_ints(self, :as_hms_micro)
      end

      def as_hms_nano
        Native.timestamp_ints(self, :as_hms_nano)
      end

      def hour
        Native.timestamp_int(self, :hour)
      end

      def minute
        Native.timestamp_int(self, :minute)
      end

      def second
        Native.timestamp_int(self, :second)
      end

      def millisecond
        Native.timestamp_int(self, :millisecond)
      end

      def microsecond
        Native.timestamp_int(self, :microsecond)
      end

      def nanosecond
        Native.timestamp_int(self, :nanosecond)
      end

      def checked_add(duration)
        Native.timestamp_arith(self, :checked_add, Arguments.duration(duration))
      end

      def checked_sub(duration)
        Native.timestamp_arith(self, :checked_sub, Arguments.duration(duration))
      end

      def saturating_add(duration)
        Native.timestamp_arith(self, :saturating_add, Arguments.duration(duration))
      end

      def saturating_sub(duration)
        Native.timestamp_arith(self, :saturating_sub, Arguments.duration(duration))
      end

      def replace_time(time)
        Native.timestamp_replace_time(self, time)
      end

      def replace_date(date)
        Native.timestamp_replace_date(self, date)
      end

      def replace_year(year)
        Native.timestamp_replace(self, :replace_year, year)
      end

      def replace_month(month)
        Native.timestamp_replace(self, :replace_month, Arguments.month(month))
      end

      def replace_day(day)
        Native.timestamp_replace(self, :replace_day, day)
      end

      def replace_ordinal(ordinal)
        Native.timestamp_replace(self, :replace_ordinal, ordinal)
      end

      def replace_hour(hour)
        Native.timestamp_replace(self, :replace_hour, hour)
      end

      def replace_minute(minute)
        Native.timestamp_replace(self, :replace_minute, minute)
      end

      def replace_second(second)
        Native.timestamp_replace(self, :replace_second, second)
      end

      def replace_millisecond(millisecond)
        Native.timestamp_replace(self, :replace_millisecond, millisecond)
      end

      def replace_microsecond(microsecond)
        Native.timestamp_replace(self, :replace_microsecond, microsecond)
      end

      def replace_nanosecond(nanosecond)
        Native.timestamp_replace(self, :replace_nanosecond, nanosecond)
      end

      def +(duration)
        return Native.timestamp_std(self, :+, Arguments.std_duration(duration)) if duration.is_a?(Numeric)

        Native.timestamp_arith(self, :+, Arguments.duration(duration))
      end

      def -(other)
        case other
        when SignedDuration then Native.timestamp_arith(self, :-, other)
        when Numeric then Native.timestamp_std(self, :-, Arguments.std_duration(other))
        when Timestamp then Native.timestamp_difference(self, other)
        when UtcDateTime then Native.timestamp_with_utc(self, :-, other)
        when OffsetDateTime then Native.timestamp_with_offset_date_time(self, :-, other)
        when ::Time
          seconds, nanoseconds = Arguments.system_time(other)
          Native.timestamp_with_system_time(self, :-, seconds, nanoseconds)
        else raise TypeError, "no implicit conversion of #{other.class} into Ferro::Time::SignedDuration"
        end
      end

      def ==(other)
        case other
        when Timestamp then Native.timestamp_eq(self, other)
        when UtcDateTime then Native.timestamp_with_utc(self, :==, other)
        when OffsetDateTime then Native.timestamp_with_offset_date_time(self, :==, other)
        when ::Time
          seconds, nanoseconds = Arguments.system_time(other)
          Native.timestamp_with_system_time(self, :==, seconds, nanoseconds)
        else false
        end
      end

      def eql?(other)
        other.is_a?(Timestamp) && Native.timestamp_eq(self, other)
      end

      def hash
        Native.timestamp_hash(self)
      end

      def <=>(other)
        case other
        when Timestamp then Native.timestamp_cmp(self, other)
        when UtcDateTime then Native.timestamp_with_utc(self, :<=>, other)
        when OffsetDateTime then Native.timestamp_with_offset_date_time(self, :<=>, other)
        when ::Time
          seconds, nanoseconds = Arguments.system_time(other)
          Native.timestamp_with_system_time(self, :<=>, seconds, nanoseconds)
        end
      end

      def max(other)
        Ordering.greater?(self, other, Timestamp) ? self : other
      end

      def min(other)
        Ordering.greater?(self, other, Timestamp) ? other : self
      end

      def to_time
        Arguments.ruby_time(Native.timestamp_to_system_time(self))
      end

      def format(description)
        Arguments.formatted(Native.timestamp_format(self, Arguments.description(description)))
      end

      def format_into(output, description)
        Arguments.sink(output)
        pieces, count, failure = Native.timestamp_format_into(self, Arguments.description(description))
        Arguments.write_into(output, pieces, count, failure)
      end

      def to_s
        Native.timestamp_display(self)
      end

      def debug
        Native.timestamp_debug(self)
      end

      def dup
        self
      end

      def clone(freeze: true)
        raise ArgumentError, "can't unfreeze Ferro::Time::Timestamp" if freeze == false

        self
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
