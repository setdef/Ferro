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

    # time's arithmetic with Rust's +SystemTime+ on the left, as a
    # refinement of Ruby's ::Time.
    #
    # In Rust, <tt>SystemTime::now() + 5.seconds()</tt> works wherever
    # time is a dependency, because time implements +Add+ and +Sub+ for
    # std's +SystemTime+. Ruby's ::Time stands for +SystemTime+ in this gem
    # (plan 007, decision 10), and changing its <tt>+</tt> and <tt>-</tt>
    # for every program that loads the gem would reach code that never
    # asked for it. So the impls are a refinement, brought into scope with
    # +using+, as time's extension traits are (Ext; plan 027, decisions 4
    # and 5).
    #
    # Under it, <tt>time + duration</tt> and <tt>time - duration</tt> take
    # a SignedDuration and answer a ::Time in UTC, as a +SystemTime+ has no
    # offset, and <tt>time - other</tt> takes an OffsetDateTime, a
    # UtcDateTime, or a Timestamp and answers the SignedDuration from it to
    # +time+. Ruby's <tt>+=</tt> and <tt>-=</tt> are Rust's +AddAssign+ and
    # +SubAssign+. Anything else goes to Ruby's own ::Time#+ and ::Time#-,
    # unchanged. The ::Time crosses as its whole seconds and nanoseconds
    # since the epoch. Where std or time panics (a result outside
    # +SystemTime+'s range, which is narrower on Windows, or a ::Time
    # time's <tt>From<SystemTime></tt> cannot convert), this raises
    # +RangeError+ with the panic's text.
    #
    # Comparison needs no refinement: Ruby's ::Time#<=> asks the gem's
    # value when the other is not a ::Time, so <tt>time ==
    # offset_date_time</tt> and <tt>time < offset_date_time</tt> already
    # answer as time's +PartialEq+ and +PartialOrd+ for +SystemTime+ do.
    #
    # Mirrors time's +Add+, +Sub+, +AddAssign+, and +SubAssign+ of
    # SignedDuration for +SystemTime+ (<tt>src/signed_duration.rs:1939-2000</tt>),
    # and its +Sub+ of OffsetDateTime, UtcDateTime, and Timestamp for
    # +SystemTime+ (<tt>src/interop/offsetdatetime_systemtime.rs:19-29</tt>,
    # <tt>src/interop/utcdatetime_systemtime.rs:20-31</tt>,
    # <tt>src/interop/systemdatetime_timestamp.rs:25-37</tt>).
    #
    # === Example
    #
    #   using Ferro::Time::SystemTimeArithmetic
    #
    #   epoch = ::Time.at(0)
    #   epoch + Ferro::Time::Duration::HOUR # => ::Time.utc(1970, 1, 1, 1)
    #   (epoch - Ferro::Time::UtcDateTime::UNIX_EPOCH) == Ferro::Time::Duration::ZERO # => true
    #   epoch + 1 # => ::Time.at(1)
    module SystemTimeArithmetic
      refine ::Time do
        # This instant plus +other+: time's <tt>Add<SignedDuration> for
        # SystemTime</tt> given a SignedDuration, and Ruby's own ::Time#+
        # given anything else.
        #
        # [other] SignedDuration, or what ::Time#+ takes.
        def +(other)
          return super unless other.is_a?(SignedDuration)

          seconds, nanoseconds = Arguments.system_time(self)
          Arguments.ruby_time(Native.system_time_signed(seconds, nanoseconds, :+, other))
        end

        # This instant minus +other+: time's <tt>Sub<SignedDuration> for
        # SystemTime</tt> given a SignedDuration, the SignedDuration from
        # +other+ to this instant given an OffsetDateTime, a UtcDateTime,
        # or a Timestamp, and Ruby's own ::Time#- given anything else.
        #
        # [other] SignedDuration, OffsetDateTime, UtcDateTime, Timestamp,
        #         or what ::Time#- takes.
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
