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
    # SPDX-SnippetComment: UtcDateTime, its methods, and their docs from time 0.3.55 src/utc_date_time.rs and src/interop
    #++

    class UtcDateTime
      include Comparable

      class << self
        def now
          Arguments.wrap_as(self, Native.utc_now)
        end

        def new(date, time)
          Arguments.wrap_as(self, Native.utc_new(date, time))
        end

        def from_unix_timestamp(timestamp)
          Arguments.wrap_as(self, Native.utc_from_unix_timestamp(timestamp))
        end

        def from_unix_timestamp_nanos(timestamp)
          Arguments.wrap_as(self, Native.utc_from_unix_timestamp_nanos(timestamp))
        end

        def from(value)
          case value
          when OffsetDateTime then Arguments.wrap_as(self, Native.utc_from_offset(value))
          when Timestamp then Arguments.wrap_as(self, Native.utc_from_timestamp(value))
          when ::Time
            seconds, nanoseconds = Arguments.system_time(value)
            Arguments.wrap_as(self, Native.utc_from_system_time(seconds, nanoseconds))
          else raise TypeError, "no implicit conversion of #{value.class} into Ferro::Time::UtcDateTime"
          end
        end

        def parse(input, description)
          Arguments.wrap_as(self, Native.utc_parse(input, Arguments.description(description)))
        end

        def parse_with_defaults(input, description, defaults)
          Arguments.wrap_as(self, Native.utc_parse_with_defaults(input, Arguments.description(description), Arguments.parsed(defaults)))
        end

        def try_from(parsed)
          Arguments.wrap_as(self, Native.utc_try_from_parsed(Arguments.parsed(parsed)))
        end
      end

      UNIX_EPOCH = Native.utc_constant(:UNIX_EPOCH)

      MIN = Native.utc_constant(:MIN)

      MAX = Native.utc_constant(:MAX)

      def date
        Native.utc_date(self)
      end

      def time
        Native.utc_time(self)
      end

      def year
        Native.utc_int(self, :year)
      end

      def month
        Arguments.month_of(Native.utc_int(self, :month))
      end

      def day
        Native.utc_int(self, :day)
      end

      def ordinal
        Native.utc_int(self, :ordinal)
      end

      def iso_week
        Native.utc_int(self, :iso_week)
      end

      def sunday_based_week
        Native.utc_int(self, :sunday_based_week)
      end

      def monday_based_week
        Native.utc_int(self, :monday_based_week)
      end

      def to_calendar_date
        Arguments.calendar_date(Native.utc_ints(self, :to_calendar_date))
      end

      def to_ordinal_date
        Native.utc_ints(self, :to_ordinal_date)
      end

      def to_iso_week_date
        Arguments.iso_week_date(Native.utc_ints(self, :to_iso_week_date))
      end

      def weekday
        Arguments.weekday_of(Native.utc_int(self, :weekday))
      end

      def to_julian_day
        Native.utc_int(self, :to_julian_day)
      end

      def hour
        Native.utc_int(self, :hour)
      end

      def minute
        Native.utc_int(self, :minute)
      end

      def second
        Native.utc_int(self, :second)
      end

      def millisecond
        Native.utc_int(self, :millisecond)
      end

      def microsecond
        Native.utc_int(self, :microsecond)
      end

      def nanosecond
        Native.utc_int(self, :nanosecond)
      end

      def as_hms
        Native.utc_ints(self, :as_hms)
      end

      def as_hms_milli
        Native.utc_ints(self, :as_hms_milli)
      end

      def as_hms_micro
        Native.utc_ints(self, :as_hms_micro)
      end

      def as_hms_nano
        Native.utc_ints(self, :as_hms_nano)
      end

      def checked_add(duration)
        Native.utc_arith(self, :checked_add, Arguments.duration(duration))
      end

      def checked_sub(duration)
        Native.utc_arith(self, :checked_sub, Arguments.duration(duration))
      end

      def saturating_add(duration)
        Native.utc_arith(self, :saturating_add, Arguments.duration(duration))
      end

      def saturating_sub(duration)
        Native.utc_arith(self, :saturating_sub, Arguments.duration(duration))
      end

      def +(duration)
        return Native.utc_std(self, :+, Arguments.std_duration(duration)) if duration.is_a?(Numeric)

        Native.utc_arith(self, :+, Arguments.duration(duration))
      end

      def to_offset(offset)
        Native.utc_to_offset(self, :to_offset, offset)
      end

      def checked_to_offset(offset)
        Native.utc_to_offset(self, :checked_to_offset, offset)
      end

      def unix_timestamp
        Native.utc_int(self, :unix_timestamp)
      end

      def unix_timestamp_nanos
        Native.utc_int(self, :unix_timestamp_nanos)
      end

      def replace_time(time)
        Native.utc_replace_time(self, time)
      end

      def replace_date(date)
        Native.utc_replace_date(self, date)
      end

      def replace_year(year)
        Native.utc_replace(self, :replace_year, year)
      end

      def replace_month(month)
        Native.utc_replace(self, :replace_month, Arguments.month(month))
      end

      def replace_day(day)
        Native.utc_replace(self, :replace_day, day)
      end

      def replace_ordinal(ordinal)
        Native.utc_replace(self, :replace_ordinal, ordinal)
      end

      def replace_hour(hour)
        Native.utc_replace(self, :replace_hour, hour)
      end

      def replace_minute(minute)
        Native.utc_replace(self, :replace_minute, minute)
      end

      def replace_second(second)
        Native.utc_replace(self, :replace_second, second)
      end

      def replace_millisecond(millisecond)
        Native.utc_replace(self, :replace_millisecond, millisecond)
      end

      def replace_microsecond(microsecond)
        Native.utc_replace(self, :replace_microsecond, microsecond)
      end

      def replace_nanosecond(nanosecond)
        Native.utc_replace(self, :replace_nanosecond, nanosecond)
      end

      def truncate_to_day
        Native.utc_truncate(self, :truncate_to_day)
      end

      def truncate_to_hour
        Native.utc_truncate(self, :truncate_to_hour)
      end

      def truncate_to_minute
        Native.utc_truncate(self, :truncate_to_minute)
      end

      def truncate_to_second
        Native.utc_truncate(self, :truncate_to_second)
      end

      def truncate_to_millisecond
        Native.utc_truncate(self, :truncate_to_millisecond)
      end

      def truncate_to_microsecond
        Native.utc_truncate(self, :truncate_to_microsecond)
      end

      def -(other)
        case other
        when SignedDuration then Native.utc_arith(self, :-, other)
        when Numeric then Native.utc_std(self, :-, Arguments.std_duration(other))
        when UtcDateTime then Native.utc_difference(self, other)
        when OffsetDateTime then Native.utc_difference_offset(self, other)
        when Timestamp then Native.utc_difference_timestamp(self, other)
        when ::Time
          seconds, nanoseconds = Arguments.system_time(other)
          Native.utc_with_system_time(self, :-, seconds, nanoseconds)
        else raise TypeError, "no implicit conversion of #{other.class} into Ferro::Time::SignedDuration"
        end
      end

      def ==(other)
        case other
        when UtcDateTime then Native.utc_eq(self, other)
        when OffsetDateTime then Native.utc_eq_offset(self, other)
        when ::Time
          seconds, nanoseconds = Arguments.system_time(other)
          Native.utc_with_system_time(self, :==, seconds, nanoseconds)
        when Timestamp then Native.timestamp_with_utc(other, :==, self)
        else false
        end
      end

      def eql?(other)
        other.is_a?(UtcDateTime) && Native.utc_eq(self, other)
      end

      def hash
        Native.utc_hash(self)
      end

      def <=>(other)
        case other
        when UtcDateTime then Native.utc_cmp(self, other)
        when OffsetDateTime then Native.utc_cmp_offset(self, other)
        when ::Time
          seconds, nanoseconds = Arguments.system_time(other)
          Native.utc_with_system_time(self, :<=>, seconds, nanoseconds)
        when Timestamp then -Native.timestamp_with_utc(other, :<=>, self)
        end
      end

      def max(other)
        Ordering.greater?(self, other, UtcDateTime) ? self : other
      end

      def min(other)
        Ordering.greater?(self, other, UtcDateTime) ? other : self
      end

      def to_time
        Arguments.ruby_time(Native.utc_to_system_time(self))
      end

      def format(description)
        Arguments.formatted(Native.utc_format(self, Arguments.description(description)))
      end

      def format_into(output, description)
        Arguments.sink(output)
        pieces, count, failure = Native.utc_format_into(self, Arguments.description(description))
        Arguments.write_into(output, pieces, count, failure)
      end

      def to_s
        Native.utc_display(self)
      end

      def debug
        Native.utc_debug(self)
      end

      def dup
        self
      end

      def clone(freeze: true)
        raise ArgumentError, "can't unfreeze Ferro::Time::UtcDateTime" if freeze == false

        self
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
