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
    # SPDX-SnippetComment: the extension traits and their docs from time 0.3.55 src/ext/
    #++

    module Ext
      module NumericalDuration
        refine Integer do
          def nanoseconds
            Native.duration_unit(:nanoseconds, _ = self)
          end

          def microseconds
            Native.duration_unit(:microseconds, _ = self)
          end

          def milliseconds
            Native.duration_unit(:milliseconds, _ = self)
          end

          def seconds
            Native.duration_unit(:seconds, _ = self)
          end

          def minutes
            Native.duration_unit(:minutes, _ = self)
          end

          def hours
            Native.duration_unit(:hours, _ = self)
          end

          def days
            Native.duration_unit(:days, _ = self)
          end

          def weeks
            Native.duration_unit(:weeks, _ = self)
          end
        end

        refine Float do
          def nanoseconds
            Native.numerical_duration_float(:nanoseconds, _ = self)
          end

          def microseconds
            Native.numerical_duration_float(:microseconds, _ = self)
          end

          def milliseconds
            Native.numerical_duration_float(:milliseconds, _ = self)
          end

          def seconds
            Native.numerical_duration_float(:seconds, _ = self)
          end

          def minutes
            Native.numerical_duration_float(:minutes, _ = self)
          end

          def hours
            Native.numerical_duration_float(:hours, _ = self)
          end

          def days
            Native.numerical_duration_float(:days, _ = self)
          end

          def weeks
            Native.numerical_duration_float(:weeks, _ = self)
          end
        end
      end

      module NumericalStdDuration
        refine Integer do
          def std_nanoseconds
            Arguments.seconds(Native.numerical_std_integer(:std_nanoseconds, _ = self))
          end

          def std_microseconds
            Arguments.seconds(Native.numerical_std_integer(:std_microseconds, _ = self))
          end

          def std_milliseconds
            Arguments.seconds(Native.numerical_std_integer(:std_milliseconds, _ = self))
          end

          def std_seconds
            Arguments.seconds(Native.numerical_std_integer(:std_seconds, _ = self))
          end

          def std_minutes
            Arguments.seconds(Native.numerical_std_integer(:std_minutes, _ = self))
          end

          def std_hours
            Arguments.seconds(Native.numerical_std_integer(:std_hours, _ = self))
          end

          def std_days
            Arguments.seconds(Native.numerical_std_integer(:std_days, _ = self))
          end

          def std_weeks
            Arguments.seconds(Native.numerical_std_integer(:std_weeks, _ = self))
          end
        end

        refine Float do
          def std_nanoseconds
            Arguments.seconds(Native.numerical_std_float(:std_nanoseconds, _ = self))
          end

          def std_microseconds
            Arguments.seconds(Native.numerical_std_float(:std_microseconds, _ = self))
          end

          def std_milliseconds
            Arguments.seconds(Native.numerical_std_float(:std_milliseconds, _ = self))
          end

          def std_seconds
            Arguments.seconds(Native.numerical_std_float(:std_seconds, _ = self))
          end

          def std_minutes
            Arguments.seconds(Native.numerical_std_float(:std_minutes, _ = self))
          end

          def std_hours
            Arguments.seconds(Native.numerical_std_float(:std_hours, _ = self))
          end

          def std_days
            Arguments.seconds(Native.numerical_std_float(:std_days, _ = self))
          end

          def std_weeks
            Arguments.seconds(Native.numerical_std_float(:std_weeks, _ = self))
          end
        end
      end

      module InstantExt
        refine Numeric do
          def add_signed(duration)
            _ = Arguments.instant_signed(_ = self, :add_signed, duration)
          end

          def sub_signed(duration)
            _ = Arguments.instant_signed(_ = self, :sub_signed, duration)
          end

          def checked_add_signed(duration)
            Arguments.instant_signed(_ = self, :checked_add_signed, duration)
          end

          def checked_sub_signed(duration)
            Arguments.instant_signed(_ = self, :checked_sub_signed, duration)
          end

          def signed_duration_since(earlier)
            now = Process.clock_gettime(Process::CLOCK_MONOTONIC, :nanosecond)
            Native.instant_signed_duration_since(Arguments.instant_offset(_ = self, now), Arguments.instant_offset(earlier, now))
          end
        end
      end

      module SystemTimeExt
        refine ::Time do
          def checked_add_signed(duration)
            seconds, nanoseconds = Arguments.system_time(_ = self)
            parts = Native.system_time_checked_signed(seconds, nanoseconds, :checked_add_signed, Arguments.duration(duration))
            Arguments.ruby_time(parts) unless parts.nil?
          end

          def checked_sub_signed(duration)
            seconds, nanoseconds = Arguments.system_time(_ = self)
            parts = Native.system_time_checked_signed(seconds, nanoseconds, :checked_sub_signed, Arguments.duration(duration))
            Arguments.ruby_time(parts) unless parts.nil?
          end

          def signed_duration_since(earlier)
            seconds, nanoseconds = Arguments.system_time(_ = self)
            earlier_seconds, earlier_nanoseconds = Arguments.system_time(earlier)
            Native.system_time_signed_duration_since(seconds, nanoseconds, earlier_seconds, earlier_nanoseconds)
          end
        end
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
