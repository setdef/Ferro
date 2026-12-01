# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

module Ferro
  module Time
    module FormatDescription
      #--
      # SPDX-SnippetBegin
      # SPDX-License-Identifier: MIT OR Apache-2.0
      # SPDX-SnippetCopyrightText: Jacob Pratt et al.
      # SPDX-SnippetComment: Component, its variants, and their docs from time
      #   0.3.55 src/format_description/component.rs
      #++

      module Component
        def self.try_from(item)
          case item
          when BorrowedFormatItem::Component, OwnedFormatItem::Component then _ = item.deconstruct.first
          when BorrowedFormatItem, OwnedFormatItem then raise Error::DifferentVariant
          else raise TypeError, "no implicit conversion of #{item.class} into a format item"
          end
        end

        include TupleVariant

        private def check(modifier)
          Arguments.component_modifier(self.class, modifier)
          modifier
        end

        def deconstruct
          [@field]
        end

        def to_a
          deconstruct
        end

        def ==(other)
          case other
          when BorrowedFormatItem::Component, OwnedFormatItem::Component then (_ = other).deconstruct.first == self
          else other.instance_of?(self.class) && (_ = other).deconstruct == deconstruct
          end
        end

        def debug
          Native.format_item_debug(1, __send__(:encode))
        end

        private def encode
          deconstruct.first.__send__(:encode)
        end

        class Day
          include Component
        end

        class MonthShort
          include Component
        end

        class MonthLong
          include Component
        end

        class MonthNumerical
          include Component
        end

        class Ordinal
          include Component
        end

        class WeekdayShort
          include Component
        end

        class WeekdayLong
          include Component
        end

        class WeekdaySunday
          include Component
        end

        class WeekdayMonday
          include Component
        end

        class WeekNumberIso
          include Component
        end

        class WeekNumberSunday
          include Component
        end

        class WeekNumberMonday
          include Component
        end

        class CalendarYearFullExtendedRange
          include Component
        end

        class CalendarYearFullStandardRange
          include Component
        end

        class IsoYearFullExtendedRange
          include Component
        end

        class IsoYearFullStandardRange
          include Component
        end

        class CalendarYearCenturyExtendedRange
          include Component
        end

        class CalendarYearCenturyStandardRange
          include Component
        end

        class IsoYearCenturyExtendedRange
          include Component
        end

        class IsoYearCenturyStandardRange
          include Component
        end

        class CalendarYearLastTwo
          include Component
        end

        class IsoYearLastTwo
          include Component
        end

        class Hour12
          include Component
        end

        class Hour24
          include Component
        end

        class Minute
          include Component
        end

        class Period
          include Component
        end

        class Second
          include Component
        end

        class Subsecond
          include Component
        end

        class OffsetHour
          include Component
        end

        class OffsetMinute
          include Component
        end

        class OffsetSecond
          include Component
        end

        class Ignore
          include Component
        end

        class UnixTimestampSecond
          include Component
        end

        class UnixTimestampMillisecond
          include Component
        end

        class UnixTimestampMicrosecond
          include Component
        end

        class UnixTimestampNanosecond
          include Component
        end

        class End
          include Component
        end

        class Month
          include Component
        end

        class Weekday
          include Component
        end

        class WeekNumber
          include Component
        end

        class Hour
          include Component
        end

        class UnixTimestamp
          include Component
        end

        class Year
          include Component
        end

        CLASSES = { Day: Day, MonthShort: MonthShort, MonthLong: MonthLong, MonthNumerical: MonthNumerical, Ordinal: Ordinal, WeekdayShort: WeekdayShort, WeekdayLong: WeekdayLong, WeekdaySunday: WeekdaySunday, WeekdayMonday: WeekdayMonday, WeekNumberIso: WeekNumberIso, WeekNumberSunday: WeekNumberSunday, WeekNumberMonday: WeekNumberMonday, CalendarYearFullExtendedRange: CalendarYearFullExtendedRange, CalendarYearFullStandardRange: CalendarYearFullStandardRange, IsoYearFullExtendedRange: IsoYearFullExtendedRange, IsoYearFullStandardRange: IsoYearFullStandardRange, CalendarYearCenturyExtendedRange: CalendarYearCenturyExtendedRange, CalendarYearCenturyStandardRange: CalendarYearCenturyStandardRange, IsoYearCenturyExtendedRange: IsoYearCenturyExtendedRange, IsoYearCenturyStandardRange: IsoYearCenturyStandardRange, CalendarYearLastTwo: CalendarYearLastTwo, IsoYearLastTwo: IsoYearLastTwo, Hour12: Hour12, Hour24: Hour24, Minute: Minute, Period: Period, Second: Second, Subsecond: Subsecond, OffsetHour: OffsetHour, OffsetMinute: OffsetMinute, OffsetSecond: OffsetSecond, Ignore: Ignore, UnixTimestampSecond: UnixTimestampSecond, UnixTimestampMillisecond: UnixTimestampMillisecond, UnixTimestampMicrosecond: UnixTimestampMicrosecond, UnixTimestampNanosecond: UnixTimestampNanosecond, End: End, Month: Month, Weekday: Weekday, WeekNumber: WeekNumber, Hour: Hour, UnixTimestamp: UnixTimestamp, Year: Year }.freeze
        private_constant :CLASSES

        deprecate_constant :Month, :Weekday, :WeekNumber, :Hour, :UnixTimestamp, :Year
      end

      #--
      # SPDX-SnippetEnd
      #++
    end
  end
end
