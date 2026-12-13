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
    # SPDX-SnippetComment: OffsetDateTime, its methods, and their docs from time 0.3.55 src/offset_date_time.rs and src/interop
    #++

    class OffsetDateTime
      include Comparable

      class << self
        def now_utc
          Arguments.wrap_as(self, Native.offset_date_time_now_utc)
        end

        def now_local
          Arguments.wrap_as(self, Native.offset_date_time_now_local)
        end

        def new_in_offset(date, time, offset)
          Arguments.wrap_as(self, Native.offset_date_time_new_in_offset(date, time, offset))
        end

        def new_utc(date, time)
          Arguments.wrap_as(self, Native.offset_date_time_new_utc(date, time))
        end

        def from_unix_timestamp(timestamp)
          Arguments.wrap_as(self, Native.offset_date_time_from_unix_timestamp(timestamp))
        end

        def from_unix_timestamp_nanos(timestamp)
          Arguments.wrap_as(self, Native.offset_date_time_from_unix_timestamp_nanos(timestamp))
        end

        def from(value)
          case value
          when UtcDateTime then Arguments.wrap_as(self, Native.offset_date_time_from_utc(value))
          when Timestamp then Arguments.wrap_as(self, Native.offset_date_time_from_timestamp(value))
          when ::Time
            seconds, nanoseconds = Arguments.system_time(value)
            Arguments.wrap_as(self, Native.offset_date_time_from_system_time(seconds, nanoseconds))
          else raise TypeError, "no implicit conversion of #{value.class} into Ferro::Time::OffsetDateTime"
          end
        end

        def parse(input, description)
          Arguments.wrap_as(self, Native.offset_date_time_parse(input, Arguments.description(description)))
        end

        def parse_with_defaults(input, description, defaults)
          Arguments.wrap_as(self, Native.offset_date_time_parse_with_defaults(input, Arguments.description(description), Arguments.parsed(defaults)))
        end

        def try_from(parsed)
          Arguments.wrap_as(self, Native.offset_date_time_try_from_parsed(Arguments.parsed(parsed)))
        end
      end

      UNIX_EPOCH = Native.offset_date_time_constant(:UNIX_EPOCH)

      def to_offset(offset)
        Native.offset_date_time_to_offset(self, :to_offset, offset)
      end

      def checked_to_offset(offset)
        Native.offset_date_time_to_offset(self, :checked_to_offset, offset)
      end

      def to_utc
        Native.offset_date_time_to_utc(self, :to_utc)
      end

      def checked_to_utc
        Native.offset_date_time_to_utc(self, :checked_to_utc)
      end

      def offset
        Native.offset_date_time_offset(self)
      end

      def unix_timestamp
        Native.offset_date_time_int(self, :unix_timestamp)
      end

      def unix_timestamp_nanos
        Native.offset_date_time_int(self, :unix_timestamp_nanos)
      end

      def date
        Native.offset_date_time_date(self)
      end

      def time
        Native.offset_date_time_time(self)
      end

      def year
        Native.offset_date_time_int(self, :year)
      end

      def month
        Arguments.month_of(Native.offset_date_time_int(self, :month))
      end

      def day
        Native.offset_date_time_int(self, :day)
      end

      def ordinal
        Native.offset_date_time_int(self, :ordinal)
      end

      def iso_week
        Native.offset_date_time_int(self, :iso_week)
      end

      def sunday_based_week
        Native.offset_date_time_int(self, :sunday_based_week)
      end

      def monday_based_week
        Native.offset_date_time_int(self, :monday_based_week)
      end

      def to_calendar_date
        Arguments.calendar_date(Native.offset_date_time_ints(self, :to_calendar_date))
      end

      def to_ordinal_date
        Native.offset_date_time_ints(self, :to_ordinal_date)
      end

      def to_iso_week_date
        Arguments.iso_week_date(Native.offset_date_time_ints(self, :to_iso_week_date))
      end

      def weekday
        Arguments.weekday_of(Native.offset_date_time_int(self, :weekday))
      end

      def to_julian_day
        Native.offset_date_time_int(self, :to_julian_day)
      end

      def hour
        Native.offset_date_time_int(self, :hour)
      end

      def minute
        Native.offset_date_time_int(self, :minute)
      end

      def second
        Native.offset_date_time_int(self, :second)
      end

      def millisecond
        Native.offset_date_time_int(self, :millisecond)
      end

      def microsecond
        Native.offset_date_time_int(self, :microsecond)
      end

      def nanosecond
        Native.offset_date_time_int(self, :nanosecond)
      end

      def to_hms
        Native.offset_date_time_ints(self, :to_hms)
      end

      def to_hms_milli
        Native.offset_date_time_ints(self, :to_hms_milli)
      end

      def to_hms_micro
        Native.offset_date_time_ints(self, :to_hms_micro)
      end

      def to_hms_nano
        Native.offset_date_time_ints(self, :to_hms_nano)
      end

      def checked_add(duration)
        Native.offset_date_time_arith(self, :checked_add, Arguments.duration(duration))
      end

      def checked_sub(duration)
        Native.offset_date_time_arith(self, :checked_sub, Arguments.duration(duration))
      end

      def saturating_add(duration)
        Native.offset_date_time_arith(self, :saturating_add, Arguments.duration(duration))
      end

      def saturating_sub(duration)
        Native.offset_date_time_arith(self, :saturating_sub, Arguments.duration(duration))
      end

      def +(duration)
        return Native.offset_date_time_std(self, :+, Arguments.std_duration(duration)) if duration.is_a?(Numeric)

        Native.offset_date_time_arith(self, :+, Arguments.duration(duration))
      end

      def replace_time(time)
        Native.offset_date_time_replace_time(self, time)
      end

      def replace_date(date)
        Native.offset_date_time_replace_date(self, date)
      end

      def replace_date_time(date_time)
        Native.offset_date_time_replace_date_time(self, date_time)
      end

      def replace_offset(offset)
        Native.offset_date_time_replace_offset(self, offset)
      end

      def replace_year(year)
        Native.offset_date_time_replace(self, :replace_year, year)
      end

      def replace_month(month)
        Native.offset_date_time_replace(self, :replace_month, Arguments.month(month))
      end

      def replace_day(day)
        Native.offset_date_time_replace(self, :replace_day, day)
      end

      def replace_ordinal(ordinal)
        Native.offset_date_time_replace(self, :replace_ordinal, ordinal)
      end

      def replace_hour(hour)
        Native.offset_date_time_replace(self, :replace_hour, hour)
      end

      def replace_minute(minute)
        Native.offset_date_time_replace(self, :replace_minute, minute)
      end

      def replace_second(second)
        Native.offset_date_time_replace(self, :replace_second, second)
      end

      def replace_millisecond(millisecond)
        Native.offset_date_time_replace(self, :replace_millisecond, millisecond)
      end

      def replace_microsecond(microsecond)
        Native.offset_date_time_replace(self, :replace_microsecond, microsecond)
      end

      def replace_nanosecond(nanosecond)
        Native.offset_date_time_replace(self, :replace_nanosecond, nanosecond)
      end

      def truncate_to_day
        Native.offset_date_time_truncate(self, :truncate_to_day)
      end

      def truncate_to_hour
        Native.offset_date_time_truncate(self, :truncate_to_hour)
      end

      def truncate_to_minute
        Native.offset_date_time_truncate(self, :truncate_to_minute)
      end

      def truncate_to_second
        Native.offset_date_time_truncate(self, :truncate_to_second)
      end

      def truncate_to_millisecond
        Native.offset_date_time_truncate(self, :truncate_to_millisecond)
      end

      def truncate_to_microsecond
        Native.offset_date_time_truncate(self, :truncate_to_microsecond)
      end

      def -(other)
        case other
        when SignedDuration then Native.offset_date_time_arith(self, :-, other)
        when Numeric then Native.offset_date_time_std(self, :-, Arguments.std_duration(other))
        when OffsetDateTime then Native.offset_date_time_difference(self, other)
        when UtcDateTime then Native.offset_date_time_difference_utc(self, other)
        when Timestamp then Native.offset_date_time_difference_timestamp(self, other)
        when ::Time
          seconds, nanoseconds = Arguments.system_time(other)
          Native.offset_date_time_with_system_time(self, :-, seconds, nanoseconds)
        else raise TypeError, "no implicit conversion of #{other.class} into Ferro::Time::SignedDuration"
        end
      end

      def ==(other)
        case other
        when OffsetDateTime then Native.offset_date_time_eq(self, other)
        when UtcDateTime then Native.offset_date_time_eq_utc(self, other)
        when ::Time
          seconds, nanoseconds = Arguments.system_time(other)
          Native.offset_date_time_with_system_time(self, :==, seconds, nanoseconds)
        when Timestamp then Native.timestamp_with_offset_date_time(other, :==, self)
        else false
        end
      end

      def eql?(other)
        other.is_a?(OffsetDateTime) && Native.offset_date_time_eq(self, other)
      end

      def hash
        Native.offset_date_time_hash(self)
      end

      def <=>(other)
        case other
        when OffsetDateTime then Native.offset_date_time_cmp(self, other)
        when UtcDateTime then Native.offset_date_time_cmp_utc(self, other)
        when ::Time
          seconds, nanoseconds = Arguments.system_time(other)
          Native.offset_date_time_with_system_time(self, :<=>, seconds, nanoseconds)
        when Timestamp then -Native.timestamp_with_offset_date_time(other, :<=>, self)
        end
      end

      def max(other)
        Ordering.greater?(self, other, OffsetDateTime) ? self : other
      end

      def min(other)
        Ordering.greater?(self, other, OffsetDateTime) ? other : self
      end

      def to_time
        Arguments.ruby_time(Native.offset_date_time_to_system_time(self))
      end

      def format(description)
        Arguments.formatted(Native.offset_date_time_format(self, Arguments.description(description)))
      end

      def format_into(output, description)
        Arguments.sink(output)
        pieces, count, failure = Native.offset_date_time_format_into(self, Arguments.description(description))
        Arguments.write_into(output, pieces, count, failure)
      end

      def to_s
        Native.offset_date_time_display(self)
      end

      def debug
        Native.offset_date_time_debug(self)
      end

      def dup
        self
      end

      def clone(freeze: true)
        raise ArgumentError, "can't unfreeze Ferro::Time::OffsetDateTime" if freeze == false

        self
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
