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
    # SPDX-SnippetComment: Time, its methods, and their docs from time 0.3.55 src/time.rs
    #++

    class Time
      include Comparable

      class << self
        def from_hms(hour, minute, second)
          Arguments.wrap_as(self, Native.time_from_hms(hour, minute, second))
        end

        def from_hms_milli(hour, minute, second, millisecond)
          Arguments.wrap_as(self, Native.time_from_hms_milli(hour, minute, second, millisecond))
        end

        def from_hms_micro(hour, minute, second, microsecond)
          Arguments.wrap_as(self, Native.time_from_hms_micro(hour, minute, second, microsecond))
        end

        def from_hms_nano(hour, minute, second, nanosecond)
          Arguments.wrap_as(self, Native.time_from_hms_nano(hour, minute, second, nanosecond))
        end

        def parse(input, description)
          Arguments.wrap_as(self, Native.time_parse(input, Arguments.description(description)))
        end

        def parse_with_defaults(input, description, defaults)
          Arguments.wrap_as(self, Native.time_parse_with_defaults(input, Arguments.description(description), Arguments.parsed(defaults)))
        end

        def try_from(parsed)
          Arguments.wrap_as(self, Native.time_try_from_parsed(Arguments.parsed(parsed)))
        end
      end

      MIDNIGHT = Native.time_constant(:MIDNIGHT)

      MAX = Native.time_constant(:MAX)

      def hour
        Native.time_int(self, :hour)
      end

      def minute
        Native.time_int(self, :minute)
      end

      def second
        Native.time_int(self, :second)
      end

      def millisecond
        Native.time_int(self, :millisecond)
      end

      def microsecond
        Native.time_int(self, :microsecond)
      end

      def nanosecond
        Native.time_int(self, :nanosecond)
      end

      def as_hms
        Native.time_ints(self, :as_hms)
      end

      def as_hms_milli
        Native.time_ints(self, :as_hms_milli)
      end

      def as_hms_micro
        Native.time_ints(self, :as_hms_micro)
      end

      def as_hms_nano
        Native.time_ints(self, :as_hms_nano)
      end

      def duration_until(other)
        Native.time_between(self, :duration_until, other)
      end

      def duration_since(other)
        Native.time_between(self, :duration_since, other)
      end

      def replace_hour(hour)
        Native.time_replace(self, :replace_hour, hour)
      end

      def replace_minute(minute)
        Native.time_replace(self, :replace_minute, minute)
      end

      def replace_second(second)
        Native.time_replace(self, :replace_second, second)
      end

      def replace_millisecond(millisecond)
        Native.time_replace(self, :replace_millisecond, millisecond)
      end

      def replace_microsecond(microsecond)
        Native.time_replace(self, :replace_microsecond, microsecond)
      end

      def replace_nanosecond(nanosecond)
        Native.time_replace(self, :replace_nanosecond, nanosecond)
      end

      def truncate_to_hour
        Native.time_truncate(self, :truncate_to_hour)
      end

      def truncate_to_minute
        Native.time_truncate(self, :truncate_to_minute)
      end

      def truncate_to_second
        Native.time_truncate(self, :truncate_to_second)
      end

      def truncate_to_millisecond
        Native.time_truncate(self, :truncate_to_millisecond)
      end

      def truncate_to_microsecond
        Native.time_truncate(self, :truncate_to_microsecond)
      end

      def +(duration)
        return Native.time_std(self, :+, Arguments.std_duration(duration)) if duration.is_a?(Numeric)

        Native.time_arith(self, :+, Arguments.duration(duration))
      end

      def -(other)
        case other
        when SignedDuration then Native.time_arith(self, :-, other)
        when Time then Native.time_between(self, :-, other)
        when Numeric then Native.time_std(self, :-, Arguments.std_duration(other))
        else raise TypeError, "no implicit conversion of #{other.class} into Ferro::Time::SignedDuration"
        end
      end

      def format(description)
        Arguments.formatted(Native.time_format(self, Arguments.description(description)))
      end

      def format_into(output, description)
        Arguments.sink(output)
        pieces, count, failure = Native.time_format_into(self, Arguments.description(description))
        Arguments.write_into(output, pieces, count, failure)
      end

      def ==(other)
        other.is_a?(Time) && Native.time_eq(self, other)
      end

      def eql?(other)
        other.is_a?(Time) && Native.time_eq(self, other)
      end

      def hash
        Native.time_hash(self)
      end

      def <=>(other)
        Native.time_cmp(self, other) if other.is_a?(Time)
      end

      def max(other)
        Ordering.greater?(self, other, Time) ? self : other
      end

      def min(other)
        Ordering.greater?(self, other, Time) ? other : self
      end

      def to_s
        Native.time_display(self)
      end

      def debug
        Native.time_debug(self)
      end

      def dup
        self
      end

      def clone(freeze: true)
        raise ArgumentError, "can't unfreeze Ferro::Time::Time" if freeze == false

        self
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
