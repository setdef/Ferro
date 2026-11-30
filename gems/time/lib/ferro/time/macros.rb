# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

module Ferro
  module Time
    def self.date(input)
      year, ordinal = Native.macro_date(input)
      Date.from_ordinal_date(year, ordinal)
    end

    def self.time(input)
      hour, minute, second, nanosecond = Native.macro_time(input)
      Ferro::Time::Time.from_hms_nano(hour, minute, second, nanosecond)
    end

    def self.offset(input)
      hours, minutes, seconds = Native.macro_offset(input)
      UtcOffset.from_hms(hours, minutes, seconds)
    end

    def self.datetime(input)
      date, time, offset = Native.macro_datetime(input)
      plain = PlainDateTime.new(Ferro::Time.__send__(:date_of, date), Ferro::Time.__send__(:time_of, time))
      return plain unless offset

      plain.assume_offset(UtcOffset.from_hms(offset[0], offset[1], offset[2]))
    end

    def self.utc_datetime(input)
      date, time = Native.macro_utc_datetime(input)
      UtcDateTime.new(Ferro::Time.__send__(:date_of, date), Ferro::Time.__send__(:time_of, time))
    end

    def self.timestamp(input)
      seconds, nanoseconds = Native.macro_timestamp(input)
      # time-macros computes a whole second before 1970 as a billion
      # nanoseconds, which rustc refuses as it evaluates the expansion.
      raise ArgumentError, "`assume` called with `false`" if nanoseconds > 999_999_999

      Timestamp.new(seconds, nanoseconds)
    end

    def self.date_of(date)
      Date.from_ordinal_date(date[0], date[1])
    end
    private_class_method :date_of

    def self.time_of(time)
      Ferro::Time::Time.from_hms_nano(time[0], time[1], time[2], time[3])
    end
    private_class_method :time_of
  end
end
