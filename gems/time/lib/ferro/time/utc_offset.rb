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
    # SPDX-SnippetComment: UtcOffset, its methods, and their docs from time 0.3.55 src/utc_offset.rs
    #++

    class UtcOffset
      include Comparable

      class << self
        def from_hms(hours, minutes, seconds)
          Arguments.wrap_as(self, Native.utc_offset_from_hms(hours, minutes, seconds))
        end

        def from_whole_seconds(seconds)
          Arguments.wrap_as(self, Native.utc_offset_from_whole_seconds(seconds))
        end

        def local_offset_at(datetime)
          Arguments.wrap_as(self, Native.utc_offset_local_offset_at(datetime))
        end

        def current_local_offset
          Arguments.wrap_as(self, Native.utc_offset_current_local_offset)
        end

        def parse(input, description)
          Arguments.wrap_as(self, Native.utc_offset_parse(input, Arguments.description(description)))
        end

        def parse_with_defaults(input, description, defaults)
          Arguments.wrap_as(self, Native.utc_offset_parse_with_defaults(input, Arguments.description(description), Arguments.parsed(defaults)))
        end

        def try_from(parsed)
          Arguments.wrap_as(self, Native.utc_offset_try_from_parsed(Arguments.parsed(parsed)))
        end
      end

      UTC = Native.utc_offset_constant(:UTC)

      def as_hms
        Native.utc_offset_as_hms(self)
      end

      def whole_hours
        Native.utc_offset_int(self, :whole_hours)
      end

      def whole_minutes
        Native.utc_offset_int(self, :whole_minutes)
      end

      def minutes_past_hour
        Native.utc_offset_int(self, :minutes_past_hour)
      end

      def whole_seconds
        Native.utc_offset_int(self, :whole_seconds)
      end

      def seconds_past_minute
        Native.utc_offset_int(self, :seconds_past_minute)
      end

      def is_utc
        Native.utc_offset_bool(self, :is_utc)
      end

      def is_positive
        Native.utc_offset_bool(self, :is_positive)
      end

      def is_negative
        Native.utc_offset_bool(self, :is_negative)
      end

      def -@
        Native.utc_offset_neg(self)
      end

      def format(description)
        Arguments.formatted(Native.utc_offset_format(self, Arguments.description(description)))
      end

      def format_into(output, description)
        Arguments.sink(output)
        pieces, count, failure = Native.utc_offset_format_into(self, Arguments.description(description))
        Arguments.write_into(output, pieces, count, failure)
      end

      def ==(other)
        other.is_a?(UtcOffset) && Native.utc_offset_eq(self, other)
      end

      def eql?(other)
        other.is_a?(UtcOffset) && Native.utc_offset_eq(self, other)
      end

      def hash
        Native.utc_offset_hash(self)
      end

      def <=>(other)
        Native.utc_offset_cmp(self, other) if other.is_a?(UtcOffset)
      end

      def max(other)
        Ordering.greater?(self, other, UtcOffset) ? self : other
      end

      def min(other)
        Ordering.greater?(self, other, UtcOffset) ? other : self
      end

      def to_s
        Native.utc_offset_display(self)
      end

      def debug
        Native.utc_offset_debug(self)
      end

      def dup
        self
      end

      def clone(freeze: true)
        raise ArgumentError, "can't unfreeze Ferro::Time::UtcOffset" if freeze == false

        self
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
