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
    # SPDX-SnippetComment: time 0.3.55's impls with SystemTime on the left
    #   and their docs: src/signed_duration.rs:1939-2000,
    #   src/interop/offsetdatetime_systemtime.rs:19-29,
    #   src/interop/utcdatetime_systemtime.rs:20-31,
    #   src/interop/systemdatetime_timestamp.rs:25-37
    #++

    module SystemTimeArithmetic
      refine ::Time do
        def +(other)
          return super unless other.is_a?(SignedDuration)

          seconds, nanoseconds = Arguments.system_time(self)
          Arguments.ruby_time(Native.system_time_signed(seconds, nanoseconds, :+, other))
        end

        def -(other)
          return super unless [SignedDuration, UtcDateTime, OffsetDateTime, Timestamp].any? { |type| other.is_a?(type) }

          seconds, nanoseconds = Arguments.system_time(self)
          case other
          when SignedDuration then Arguments.ruby_time(Native.system_time_signed(seconds, nanoseconds, :-, other))
          when UtcDateTime then Native.system_time_minus_utc(seconds, nanoseconds, other)
          when OffsetDateTime then Native.system_time_minus_offset_date_time(seconds, nanoseconds, other)
          else Native.system_time_minus_timestamp(seconds, nanoseconds, _ = other)
          end
        end
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
