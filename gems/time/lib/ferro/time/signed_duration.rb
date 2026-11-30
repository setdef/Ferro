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
    # SPDX-SnippetComment: SignedDuration, its methods, and their docs from time 0.3.55 src/signed_duration.rs
    #++

    class SignedDuration
      include Comparable

      class << self
        def default
          ZERO
        end

        def new(seconds, nanoseconds)
          Native.duration_new(seconds, nanoseconds)
        end

        def weeks(weeks)
          Native.duration_unit(:weeks, weeks)
        end

        def days(days)
          Native.duration_unit(:days, days)
        end

        def hours(hours)
          Native.duration_unit(:hours, hours)
        end

        def minutes(minutes)
          Native.duration_unit(:minutes, minutes)
        end

        def seconds(seconds)
          Native.duration_unit(:seconds, seconds)
        end

        def milliseconds(milliseconds)
          Native.duration_unit(:milliseconds, milliseconds)
        end

        def microseconds(microseconds)
          Native.duration_unit(:microseconds, microseconds)
        end

        def nanoseconds(nanoseconds)
          Native.duration_unit(:nanoseconds, nanoseconds)
        end

        def nanoseconds_i128(nanoseconds)
          Native.duration_nanoseconds_i128(nanoseconds)
        end

        def seconds_f64(seconds)
          Native.duration_float(:seconds_f64, seconds)
        end

        def seconds_f32(seconds)
          Native.duration_float32(:seconds_f32, seconds)
        end

        def saturating_seconds_f64(seconds)
          Native.duration_float(:saturating_seconds_f64, seconds)
        end

        def saturating_seconds_f32(seconds)
          Native.duration_float32(:saturating_seconds_f32, seconds)
        end

        def checked_seconds_f64(seconds)
          Native.duration_checked_float(seconds)
        end

        def checked_seconds_f32(seconds)
          Native.duration_checked_float32(seconds)
        end

        def try_from(seconds)
          Native.duration_try_from_std(Arguments.std_duration(seconds))
        end
      end

      ZERO = Native.duration_constant(:ZERO)

      NANOSECOND = Native.duration_constant(:NANOSECOND)

      MICROSECOND = Native.duration_constant(:MICROSECOND)

      MILLISECOND = Native.duration_constant(:MILLISECOND)

      SECOND = Native.duration_constant(:SECOND)

      MINUTE = Native.duration_constant(:MINUTE)

      HOUR = Native.duration_constant(:HOUR)

      DAY = Native.duration_constant(:DAY)

      WEEK = Native.duration_constant(:WEEK)

      MIN = Native.duration_constant(:MIN)

      MAX = Native.duration_constant(:MAX)

      def is_zero
        Native.duration_bool(self, :is_zero)
      end

      def is_negative
        Native.duration_bool(self, :is_negative)
      end

      def is_positive
        Native.duration_bool(self, :is_positive)
      end

      def abs
        Native.duration_abs(self)
      end

      def unsigned_abs
        Arguments.seconds(Native.duration_unsigned_abs(self))
      end

      def to_r
        Arguments.seconds(Native.duration_to_std(self))
      end

      def whole_weeks
        Native.duration_int(self, :whole_weeks)
      end

      def whole_days
        Native.duration_int(self, :whole_days)
      end

      def whole_hours
        Native.duration_int(self, :whole_hours)
      end

      def whole_minutes
        Native.duration_int(self, :whole_minutes)
      end

      def whole_seconds
        Native.duration_int(self, :whole_seconds)
      end

      def whole_milliseconds
        Native.duration_int(self, :whole_milliseconds)
      end

      def subsec_milliseconds
        Native.duration_int(self, :subsec_milliseconds)
      end

      def whole_microseconds
        Native.duration_int(self, :whole_microseconds)
      end

      def subsec_microseconds
        Native.duration_int(self, :subsec_microseconds)
      end

      def whole_nanoseconds
        Native.duration_int(self, :whole_nanoseconds)
      end

      def subsec_nanoseconds
        Native.duration_int(self, :subsec_nanoseconds)
      end

      def as_seconds_f64
        Native.duration_as_float(self, :as_seconds_f64)
      end

      def as_seconds_f32
        Native.duration_as_float(self, :as_seconds_f32)
      end

      def checked_add(rhs)
        Native.duration_with(self, :checked_add, Arguments.duration(rhs))
      end

      def checked_sub(rhs)
        Native.duration_with(self, :checked_sub, Arguments.duration(rhs))
      end

      def saturating_add(rhs)
        Native.duration_with(self, :saturating_add, Arguments.duration(rhs))
      end

      def saturating_sub(rhs)
        Native.duration_with(self, :saturating_sub, Arguments.duration(rhs))
      end

      def checked_mul(rhs)
        Native.duration_by(self, :checked_mul, rhs)
      end

      def checked_div(rhs)
        Native.duration_by(self, :checked_div, rhs)
      end

      def saturating_mul(rhs)
        Native.duration_by(self, :saturating_mul, rhs)
      end

      def checked_neg
        Native.duration_checked_neg(self)
      end

      def +(rhs)
        return Native.duration_std(self, :+, Arguments.std_duration(rhs)) if rhs.is_a?(Numeric)

        Native.duration_op(self, :+, Arguments.duration(rhs))
      end

      def -(rhs)
        return Native.duration_std(self, :-, Arguments.std_duration(rhs)) if rhs.is_a?(Numeric)

        Native.duration_op(self, :-, Arguments.duration(rhs))
      end

      def -@
        Native.duration_op(self, :-@, self)
      end

      def *(rhs)
        case rhs
        when Integer then Native.duration_scale_int(self, :*, rhs)
        when Float then Native.duration_scale_float(self, :*, rhs)
        else raise TypeError, "#{rhs.class} can't be coerced into Ferro::Time::SignedDuration"
        end
      end

      def coerce(number)
        raise TypeError, "#{number.class} can't be coerced into Ferro::Time::SignedDuration" unless number.is_a?(Numeric)

        [Scalar.new(number), self]
      end

      def /(rhs)
        case rhs
        when Integer then Native.duration_scale_int(self, :/, rhs)
        when Float then Native.duration_scale_float(self, :/, rhs)
        when SignedDuration then Native.duration_ratio(self, rhs)
        else raise TypeError, "#{rhs.class} can't be coerced into Ferro::Time::SignedDuration"
        end
      end

      def ==(other)
        case other
        when SignedDuration then Native.duration_eq(self, other)
        when Numeric
          std = Arguments.std_duration_or_nil(other)
          !std.nil? && Native.duration_std_eq(self, std)
        else false
        end
      end

      def eql?(other)
        other.is_a?(SignedDuration) && Native.duration_eq(self, other)
      end

      def hash
        Native.duration_hash(self)
      end

      def <=>(other)
        case other
        when SignedDuration then Native.duration_cmp(self, other)
        when Numeric
          std = Arguments.std_duration_or_nil(other)
          Native.duration_std_cmp(self, std) unless std.nil?
        end
      end

      def to_s(precision = nil)
        return Native.duration_display(self) if precision.nil?

        Native.duration_display_precision(self, precision)
      end

      def debug
        Native.duration_debug(self)
      end

      def dup
        self
      end

      def clone(freeze: true)
        raise ArgumentError, "can't unfreeze Ferro::Time::SignedDuration" if freeze == false

        self
      end

      class Scalar
        def initialize(number)
          @number = number
          freeze
        end

        def *(other)
          case (number = @number)
          when Integer, Float then other * number
          else method_missing(:*, other)
          end
        end

        def +(other)
          other + @number
        end

        def -(other)
          Native.duration_std(other, :rsub, Arguments.std_duration(@number))
        end

        def /(other)
          Native.std_duration_ratio(Arguments.std_duration(@number), other)
        end

        def <=>(other)
          std = Arguments.std_duration_or_nil(@number)
          Native.std_duration_cmp(std, other) unless std.nil?
        end

        def <(other)
          (self <=> other)&.negative?
        end

        def <=(other)
          order = self <=> other
          order <= 0 unless order.nil?
        end

        def >(other)
          (self <=> other)&.positive?
        end

        def >=(other)
          order = self <=> other
          order >= 0 unless order.nil?
        end

        def method_missing(_name, *_args)
          raise TypeError, "Ferro::Time::SignedDuration can't be coerced into #{@number.class}"
        end

        def respond_to_missing?(_name, _include_private) # :nodoc:
          false
        end
      end
      private_constant :Scalar
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
