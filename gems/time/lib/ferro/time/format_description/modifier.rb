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
      # SPDX-SnippetComment: the modifiers, their defaults, and their docs from
      #   time 0.3.55 src/format_description/modifier.rs
      #++

      module Modifier
        module Value # :nodoc:
          include HashByIdentity

          def initialize(**fields)
            kinds = self.class.const_get(:KINDS)
            fields.each { |name, value| Arguments.modifier_field(kinds.fetch(name), value) }
            super
          end

          def debug
            Native.format_item_debug(2, __send__(:encode))
          end

          private def encode
            kinds = self.class.const_get(:KINDS)
            [self.class.name.to_s.split("::").last.to_s] + kinds.keys.map { |name| Arguments.encode_field(__send__(name)) }
          end
        end
        private_constant :Value

        class Enum # :nodoc:
          private_class_method :new

          def initialize(index, name)
            @index = index
            @name = name
            freeze
          end

          def debug
            Native.modifier_enum_debug(self.class.name.to_s.split("::").last.to_s.to_sym, @index)
          end

          def dup
            self
          end

          def clone(freeze: true)
            raise ArgumentError, "can't unfreeze #{self.class.name}" if freeze == false

            self
          end

          private attr_reader :index
        end
        private_constant :Enum

        class MonthRepr < Enum
          def self.default
            Numerical
          end

          Numerical = new(0, :Numerical)

          Long = new(1, :Long)

          Short = new(2, :Short)

          ALL = [Numerical, Long, Short].freeze
          private_constant :ALL
        end

        class WeekdayRepr < Enum
          def self.default
            Long
          end

          Short = new(0, :Short)

          Long = new(1, :Long)

          Sunday = new(2, :Sunday)

          Monday = new(3, :Monday)

          ALL = [Short, Long, Sunday, Monday].freeze
          private_constant :ALL
        end

        class WeekNumberRepr < Enum
          def self.default
            Iso
          end

          Iso = new(0, :Iso)

          Sunday = new(1, :Sunday)

          Monday = new(2, :Monday)

          ALL = [Iso, Sunday, Monday].freeze
          private_constant :ALL
        end

        class YearRepr < Enum
          def self.default
            Full
          end

          Full = new(0, :Full)

          Century = new(1, :Century)

          LastTwo = new(2, :LastTwo)

          ALL = [Full, Century, LastTwo].freeze
          private_constant :ALL
        end

        class YearRange < Enum
          def self.default
            Extended
          end

          Standard = new(0, :Standard)

          Extended = new(1, :Extended)

          ALL = [Standard, Extended].freeze
          private_constant :ALL
        end

        class SubsecondDigits < Enum
          def self.default
            OneOrMore
          end

          One = new(0, :One)

          Two = new(1, :Two)

          Three = new(2, :Three)

          Four = new(3, :Four)

          Five = new(4, :Five)

          Six = new(5, :Six)

          Seven = new(6, :Seven)

          Eight = new(7, :Eight)

          Nine = new(8, :Nine)

          OneOrMore = new(9, :OneOrMore)

          ALL = [One, Two, Three, Four, Five, Six, Seven, Eight, Nine, OneOrMore].freeze
          private_constant :ALL
        end

        class Padding < Enum
          def self.default
            Zero
          end

          Space = new(0, :Space)

          Zero = new(1, :Zero)

          None = new(2, :None)

          ALL = [Space, Zero, None].freeze
          private_constant :ALL
        end

        class UnixTimestampPrecision < Enum
          def self.default
            Second
          end

          Second = new(0, :Second)

          Millisecond = new(1, :Millisecond)

          Microsecond = new(2, :Microsecond)

          Nanosecond = new(3, :Nanosecond)

          ALL = [Second, Millisecond, Microsecond, Nanosecond].freeze
          private_constant :ALL
        end

        class TrailingInput < Enum
          def self.default
            Prohibit
          end

          Prohibit = new(0, :Prohibit)

          Discard = new(1, :Discard)

          def to_i
            Native.trailing_input_to_i(index)
          end

          ALL = [Prohibit, Discard].freeze
          private_constant :ALL
        end

        class Day < Data.define(:padding)
          include Value

          KINDS = { padding: Padding }.freeze
          private_constant :KINDS

          private_class_method :new

          def self.default
            DEFAULT
          end

          DEFAULT = new(padding: Padding::Zero)
          private_constant :DEFAULT

          def with_padding(padding)
            with(padding:)
          end
        end

        class MonthShort < Data.define(:case_sensitive)
          include Value

          KINDS = { case_sensitive: :bool }.freeze
          private_constant :KINDS

          private_class_method :new

          def self.default
            DEFAULT
          end

          DEFAULT = new(case_sensitive: true)
          private_constant :DEFAULT

          def with_case_sensitive(case_sensitive)
            with(case_sensitive:)
          end

          private :case_sensitive
        end

        class MonthLong < Data.define(:case_sensitive)
          include Value

          KINDS = { case_sensitive: :bool }.freeze
          private_constant :KINDS

          private_class_method :new

          def self.default
            DEFAULT
          end

          DEFAULT = new(case_sensitive: true)
          private_constant :DEFAULT

          def with_case_sensitive(case_sensitive)
            with(case_sensitive:)
          end

          private :case_sensitive
        end

        class MonthNumerical < Data.define(:padding)
          include Value

          KINDS = { padding: Padding }.freeze
          private_constant :KINDS

          private_class_method :new

          def self.default
            DEFAULT
          end

          DEFAULT = new(padding: Padding::Zero)
          private_constant :DEFAULT

          def with_padding(padding)
            with(padding:)
          end

          private :padding
        end

        class Month < Data.define(:padding, :repr, :case_sensitive)
          include Value

          KINDS = { padding: Padding, repr: MonthRepr, case_sensitive: :bool }.freeze
          private_constant :KINDS

          private_class_method :new

          def self.default
            DEFAULT
          end

          DEFAULT = new(padding: Padding::Zero, repr: MonthRepr::Numerical, case_sensitive: true)
          private_constant :DEFAULT

          def with_padding(padding)
            with(padding:)
          end

          def with_repr(repr)
            with(repr:)
          end

          def with_case_sensitive(case_sensitive)
            with(case_sensitive:)
          end
        end

        class Ordinal < Data.define(:padding)
          include Value

          KINDS = { padding: Padding }.freeze
          private_constant :KINDS

          private_class_method :new

          def self.default
            DEFAULT
          end

          DEFAULT = new(padding: Padding::Zero)
          private_constant :DEFAULT

          def with_padding(padding)
            with(padding:)
          end
        end

        class WeekdayShort < Data.define(:case_sensitive)
          include Value

          KINDS = { case_sensitive: :bool }.freeze
          private_constant :KINDS

          private_class_method :new

          def self.default
            DEFAULT
          end

          DEFAULT = new(case_sensitive: true)
          private_constant :DEFAULT

          def with_case_sensitive(case_sensitive)
            with(case_sensitive:)
          end

          private :case_sensitive
        end

        class WeekdayLong < Data.define(:case_sensitive)
          include Value

          KINDS = { case_sensitive: :bool }.freeze
          private_constant :KINDS

          private_class_method :new

          def self.default
            DEFAULT
          end

          DEFAULT = new(case_sensitive: true)
          private_constant :DEFAULT

          def with_case_sensitive(case_sensitive)
            with(case_sensitive:)
          end

          private :case_sensitive
        end

        class WeekdaySunday < Data.define(:one_indexed)
          include Value

          KINDS = { one_indexed: :bool }.freeze
          private_constant :KINDS

          private_class_method :new

          def self.default
            DEFAULT
          end

          DEFAULT = new(one_indexed: true)
          private_constant :DEFAULT

          def with_one_indexed(one_indexed)
            with(one_indexed:)
          end

          private :one_indexed
        end

        class WeekdayMonday < Data.define(:one_indexed)
          include Value

          KINDS = { one_indexed: :bool }.freeze
          private_constant :KINDS

          private_class_method :new

          def self.default
            DEFAULT
          end

          DEFAULT = new(one_indexed: true)
          private_constant :DEFAULT

          def with_one_indexed(one_indexed)
            with(one_indexed:)
          end

          private :one_indexed
        end

        class Weekday < Data.define(:repr, :one_indexed, :case_sensitive)
          include Value

          KINDS = { repr: WeekdayRepr, one_indexed: :bool, case_sensitive: :bool }.freeze
          private_constant :KINDS

          private_class_method :new

          def self.default
            DEFAULT
          end

          DEFAULT = new(repr: WeekdayRepr::Long, one_indexed: true, case_sensitive: true)
          private_constant :DEFAULT

          def with_repr(repr)
            with(repr:)
          end

          def with_one_indexed(one_indexed)
            with(one_indexed:)
          end

          def with_case_sensitive(case_sensitive)
            with(case_sensitive:)
          end
        end

        class WeekNumberIso < Data.define(:padding)
          include Value

          KINDS = { padding: Padding }.freeze
          private_constant :KINDS

          private_class_method :new

          def self.default
            DEFAULT
          end

          DEFAULT = new(padding: Padding::Zero)
          private_constant :DEFAULT

          def with_padding(padding)
            with(padding:)
          end
        end

        class WeekNumberSunday < Data.define(:padding)
          include Value

          KINDS = { padding: Padding }.freeze
          private_constant :KINDS

          private_class_method :new

          def self.default
            DEFAULT
          end

          DEFAULT = new(padding: Padding::Zero)
          private_constant :DEFAULT

          def with_padding(padding)
            with(padding:)
          end
        end

        class WeekNumberMonday < Data.define(:padding)
          include Value

          KINDS = { padding: Padding }.freeze
          private_constant :KINDS

          private_class_method :new

          def self.default
            DEFAULT
          end

          DEFAULT = new(padding: Padding::Zero)
          private_constant :DEFAULT

          def with_padding(padding)
            with(padding:)
          end
        end

        class WeekNumber < Data.define(:padding, :repr)
          include Value

          KINDS = { padding: Padding, repr: WeekNumberRepr }.freeze
          private_constant :KINDS

          private_class_method :new

          def self.default
            DEFAULT
          end

          DEFAULT = new(padding: Padding::Zero, repr: WeekNumberRepr::Iso)
          private_constant :DEFAULT

          def with_padding(padding)
            with(padding:)
          end

          def with_repr(repr)
            with(repr:)
          end
        end

        class CalendarYearFullExtendedRange < Data.define(:padding, :sign_is_mandatory)
          include Value

          KINDS = { padding: Padding, sign_is_mandatory: :bool }.freeze
          private_constant :KINDS

          private_class_method :new

          def self.default
            DEFAULT
          end

          DEFAULT = new(padding: Padding::Zero, sign_is_mandatory: false)
          private_constant :DEFAULT

          def with_padding(padding)
            with(padding:)
          end

          def with_sign_is_mandatory(sign_is_mandatory)
            with(sign_is_mandatory:)
          end

          private :padding, :sign_is_mandatory
        end

        class CalendarYearFullStandardRange < Data.define(:padding, :sign_is_mandatory)
          include Value

          KINDS = { padding: Padding, sign_is_mandatory: :bool }.freeze
          private_constant :KINDS

          private_class_method :new

          def self.default
            DEFAULT
          end

          DEFAULT = new(padding: Padding::Zero, sign_is_mandatory: false)
          private_constant :DEFAULT

          def with_padding(padding)
            with(padding:)
          end

          def with_sign_is_mandatory(sign_is_mandatory)
            with(sign_is_mandatory:)
          end

          private :padding, :sign_is_mandatory
        end

        class IsoYearFullExtendedRange < Data.define(:padding, :sign_is_mandatory)
          include Value

          KINDS = { padding: Padding, sign_is_mandatory: :bool }.freeze
          private_constant :KINDS

          private_class_method :new

          def self.default
            DEFAULT
          end

          DEFAULT = new(padding: Padding::Zero, sign_is_mandatory: false)
          private_constant :DEFAULT

          def with_padding(padding)
            with(padding:)
          end

          def with_sign_is_mandatory(sign_is_mandatory)
            with(sign_is_mandatory:)
          end

          private :padding, :sign_is_mandatory
        end

        class IsoYearFullStandardRange < Data.define(:padding, :sign_is_mandatory)
          include Value

          KINDS = { padding: Padding, sign_is_mandatory: :bool }.freeze
          private_constant :KINDS

          private_class_method :new

          def self.default
            DEFAULT
          end

          DEFAULT = new(padding: Padding::Zero, sign_is_mandatory: false)
          private_constant :DEFAULT

          def with_padding(padding)
            with(padding:)
          end

          def with_sign_is_mandatory(sign_is_mandatory)
            with(sign_is_mandatory:)
          end

          private :padding, :sign_is_mandatory
        end

        class CalendarYearCenturyExtendedRange < Data.define(:padding, :sign_is_mandatory)
          include Value

          KINDS = { padding: Padding, sign_is_mandatory: :bool }.freeze
          private_constant :KINDS

          private_class_method :new

          def self.default
            DEFAULT
          end

          DEFAULT = new(padding: Padding::Zero, sign_is_mandatory: false)
          private_constant :DEFAULT

          def with_padding(padding)
            with(padding:)
          end

          def with_sign_is_mandatory(sign_is_mandatory)
            with(sign_is_mandatory:)
          end

          private :padding, :sign_is_mandatory
        end

        class CalendarYearCenturyStandardRange < Data.define(:padding, :sign_is_mandatory)
          include Value

          KINDS = { padding: Padding, sign_is_mandatory: :bool }.freeze
          private_constant :KINDS

          private_class_method :new

          def self.default
            DEFAULT
          end

          DEFAULT = new(padding: Padding::Zero, sign_is_mandatory: false)
          private_constant :DEFAULT

          def with_padding(padding)
            with(padding:)
          end

          def with_sign_is_mandatory(sign_is_mandatory)
            with(sign_is_mandatory:)
          end

          private :padding, :sign_is_mandatory
        end

        class IsoYearCenturyExtendedRange < Data.define(:padding, :sign_is_mandatory)
          include Value

          KINDS = { padding: Padding, sign_is_mandatory: :bool }.freeze
          private_constant :KINDS

          private_class_method :new

          def self.default
            DEFAULT
          end

          DEFAULT = new(padding: Padding::Zero, sign_is_mandatory: false)
          private_constant :DEFAULT

          def with_padding(padding)
            with(padding:)
          end

          def with_sign_is_mandatory(sign_is_mandatory)
            with(sign_is_mandatory:)
          end

          private :padding, :sign_is_mandatory
        end

        class IsoYearCenturyStandardRange < Data.define(:padding, :sign_is_mandatory)
          include Value

          KINDS = { padding: Padding, sign_is_mandatory: :bool }.freeze
          private_constant :KINDS

          private_class_method :new

          def self.default
            DEFAULT
          end

          DEFAULT = new(padding: Padding::Zero, sign_is_mandatory: false)
          private_constant :DEFAULT

          def with_padding(padding)
            with(padding:)
          end

          def with_sign_is_mandatory(sign_is_mandatory)
            with(sign_is_mandatory:)
          end

          private :padding, :sign_is_mandatory
        end

        class CalendarYearLastTwo < Data.define(:padding)
          include Value

          KINDS = { padding: Padding }.freeze
          private_constant :KINDS

          private_class_method :new

          def self.default
            DEFAULT
          end

          DEFAULT = new(padding: Padding::Zero)
          private_constant :DEFAULT

          def with_padding(padding)
            with(padding:)
          end

          private :padding
        end

        class IsoYearLastTwo < Data.define(:padding)
          include Value

          KINDS = { padding: Padding }.freeze
          private_constant :KINDS

          private_class_method :new

          def self.default
            DEFAULT
          end

          DEFAULT = new(padding: Padding::Zero)
          private_constant :DEFAULT

          def with_padding(padding)
            with(padding:)
          end

          private :padding
        end

        class Year < Data.define(:padding, :repr, :range, :iso_week_based, :sign_is_mandatory)
          include Value

          KINDS = { padding: Padding, repr: YearRepr, range: YearRange, iso_week_based: :bool, sign_is_mandatory: :bool }.freeze
          private_constant :KINDS

          private_class_method :new

          def self.default
            DEFAULT
          end

          DEFAULT = new(padding: Padding::Zero, repr: YearRepr::Full, range: YearRange::Extended, iso_week_based: false, sign_is_mandatory: false)
          private_constant :DEFAULT

          def with_padding(padding)
            with(padding:)
          end

          def with_repr(repr)
            with(repr:)
          end

          def with_range(range)
            with(range:)
          end

          def with_iso_week_based(iso_week_based)
            with(iso_week_based:)
          end

          def with_sign_is_mandatory(sign_is_mandatory)
            with(sign_is_mandatory:)
          end
        end

        class Hour12 < Data.define(:padding)
          include Value

          KINDS = { padding: Padding }.freeze
          private_constant :KINDS

          private_class_method :new

          def self.default
            DEFAULT
          end

          DEFAULT = new(padding: Padding::Zero)
          private_constant :DEFAULT

          def with_padding(padding)
            with(padding:)
          end

          private :padding
        end

        class Hour24 < Data.define(:padding)
          include Value

          KINDS = { padding: Padding }.freeze
          private_constant :KINDS

          private_class_method :new

          def self.default
            DEFAULT
          end

          DEFAULT = new(padding: Padding::Zero)
          private_constant :DEFAULT

          def with_padding(padding)
            with(padding:)
          end

          private :padding
        end

        class Hour < Data.define(:padding, :is_12_hour_clock)
          include Value

          KINDS = { padding: Padding, is_12_hour_clock: :bool }.freeze
          private_constant :KINDS

          private_class_method :new

          def self.default
            DEFAULT
          end

          DEFAULT = new(padding: Padding::Zero, is_12_hour_clock: false)
          private_constant :DEFAULT

          def with_padding(padding)
            with(padding:)
          end

          def with_is_12_hour_clock(is_12_hour_clock)
            with(is_12_hour_clock:)
          end
        end

        class Minute < Data.define(:padding)
          include Value

          KINDS = { padding: Padding }.freeze
          private_constant :KINDS

          private_class_method :new

          def self.default
            DEFAULT
          end

          DEFAULT = new(padding: Padding::Zero)
          private_constant :DEFAULT

          def with_padding(padding)
            with(padding:)
          end
        end

        class Period < Data.define(:is_uppercase, :case_sensitive)
          include Value

          KINDS = { is_uppercase: :bool, case_sensitive: :bool }.freeze
          private_constant :KINDS

          private_class_method :new

          def self.default
            DEFAULT
          end

          DEFAULT = new(is_uppercase: true, case_sensitive: true)
          private_constant :DEFAULT

          def with_is_uppercase(is_uppercase)
            with(is_uppercase:)
          end

          def with_case_sensitive(case_sensitive)
            with(case_sensitive:)
          end
        end

        class Second < Data.define(:padding)
          include Value

          KINDS = { padding: Padding }.freeze
          private_constant :KINDS

          private_class_method :new

          def self.default
            DEFAULT
          end

          DEFAULT = new(padding: Padding::Zero)
          private_constant :DEFAULT

          def with_padding(padding)
            with(padding:)
          end
        end

        class Subsecond < Data.define(:digits)
          include Value

          KINDS = { digits: SubsecondDigits }.freeze
          private_constant :KINDS

          private_class_method :new

          def self.default
            DEFAULT
          end

          DEFAULT = new(digits: SubsecondDigits::OneOrMore)
          private_constant :DEFAULT

          def with_digits(digits)
            with(digits:)
          end
        end

        class OffsetHour < Data.define(:sign_is_mandatory, :padding)
          include Value

          KINDS = { sign_is_mandatory: :bool, padding: Padding }.freeze
          private_constant :KINDS

          private_class_method :new

          def self.default
            DEFAULT
          end

          DEFAULT = new(sign_is_mandatory: false, padding: Padding::Zero)
          private_constant :DEFAULT

          def with_sign_is_mandatory(sign_is_mandatory)
            with(sign_is_mandatory:)
          end

          def with_padding(padding)
            with(padding:)
          end
        end

        class OffsetMinute < Data.define(:padding)
          include Value

          KINDS = { padding: Padding }.freeze
          private_constant :KINDS

          private_class_method :new

          def self.default
            DEFAULT
          end

          DEFAULT = new(padding: Padding::Zero)
          private_constant :DEFAULT

          def with_padding(padding)
            with(padding:)
          end
        end

        class OffsetSecond < Data.define(:padding)
          include Value

          KINDS = { padding: Padding }.freeze
          private_constant :KINDS

          private_class_method :new

          def self.default
            DEFAULT
          end

          DEFAULT = new(padding: Padding::Zero)
          private_constant :DEFAULT

          def with_padding(padding)
            with(padding:)
          end
        end

        class Ignore < Data.define(:count)
          include Value

          KINDS = { count: :count }.freeze
          private_constant :KINDS

          private_class_method :new

          def self.count(count)
            new(count:)
          end

          def with_count(count)
            with(count:)
          end
        end

        class UnixTimestampSecond < Data.define(:sign_is_mandatory)
          include Value

          KINDS = { sign_is_mandatory: :bool }.freeze
          private_constant :KINDS

          private_class_method :new

          def self.default
            DEFAULT
          end

          DEFAULT = new(sign_is_mandatory: false)
          private_constant :DEFAULT

          def with_sign_is_mandatory(sign_is_mandatory)
            with(sign_is_mandatory:)
          end

          private :sign_is_mandatory
        end

        class UnixTimestampMillisecond < Data.define(:sign_is_mandatory)
          include Value

          KINDS = { sign_is_mandatory: :bool }.freeze
          private_constant :KINDS

          private_class_method :new

          def self.default
            DEFAULT
          end

          DEFAULT = new(sign_is_mandatory: false)
          private_constant :DEFAULT

          def with_sign_is_mandatory(sign_is_mandatory)
            with(sign_is_mandatory:)
          end

          private :sign_is_mandatory
        end

        class UnixTimestampMicrosecond < Data.define(:sign_is_mandatory)
          include Value

          KINDS = { sign_is_mandatory: :bool }.freeze
          private_constant :KINDS

          private_class_method :new

          def self.default
            DEFAULT
          end

          DEFAULT = new(sign_is_mandatory: false)
          private_constant :DEFAULT

          def with_sign_is_mandatory(sign_is_mandatory)
            with(sign_is_mandatory:)
          end

          private :sign_is_mandatory
        end

        class UnixTimestampNanosecond < Data.define(:sign_is_mandatory)
          include Value

          KINDS = { sign_is_mandatory: :bool }.freeze
          private_constant :KINDS

          private_class_method :new

          def self.default
            DEFAULT
          end

          DEFAULT = new(sign_is_mandatory: false)
          private_constant :DEFAULT

          def with_sign_is_mandatory(sign_is_mandatory)
            with(sign_is_mandatory:)
          end

          private :sign_is_mandatory
        end

        class UnixTimestamp < Data.define(:precision, :sign_is_mandatory)
          include Value

          KINDS = { precision: UnixTimestampPrecision, sign_is_mandatory: :bool }.freeze
          private_constant :KINDS

          private_class_method :new

          def self.default
            DEFAULT
          end

          DEFAULT = new(precision: UnixTimestampPrecision::Second, sign_is_mandatory: false)
          private_constant :DEFAULT

          def with_precision(precision)
            with(precision:)
          end

          def with_sign_is_mandatory(sign_is_mandatory)
            with(sign_is_mandatory:)
          end
        end

        class End < Data.define(:trailing_input)
          include Value

          KINDS = { trailing_input: TrailingInput }.freeze
          private_constant :KINDS

          private_class_method :new

          def self.default
            DEFAULT
          end

          DEFAULT = new(trailing_input: TrailingInput::Prohibit)
          private_constant :DEFAULT

          def with_trailing_input(trailing_input)
            with(trailing_input:)
          end

          private :trailing_input
        end

        CLASSES = { Day: Day, MonthShort: MonthShort, MonthLong: MonthLong, MonthNumerical: MonthNumerical, Month: Month, Ordinal: Ordinal, WeekdayShort: WeekdayShort, WeekdayLong: WeekdayLong, WeekdaySunday: WeekdaySunday, WeekdayMonday: WeekdayMonday, Weekday: Weekday, WeekNumberIso: WeekNumberIso, WeekNumberSunday: WeekNumberSunday, WeekNumberMonday: WeekNumberMonday, WeekNumber: WeekNumber, CalendarYearFullExtendedRange: CalendarYearFullExtendedRange, CalendarYearFullStandardRange: CalendarYearFullStandardRange, IsoYearFullExtendedRange: IsoYearFullExtendedRange, IsoYearFullStandardRange: IsoYearFullStandardRange, CalendarYearCenturyExtendedRange: CalendarYearCenturyExtendedRange, CalendarYearCenturyStandardRange: CalendarYearCenturyStandardRange, IsoYearCenturyExtendedRange: IsoYearCenturyExtendedRange, IsoYearCenturyStandardRange: IsoYearCenturyStandardRange, CalendarYearLastTwo: CalendarYearLastTwo, IsoYearLastTwo: IsoYearLastTwo, Year: Year, Hour12: Hour12, Hour24: Hour24, Hour: Hour, Minute: Minute, Period: Period, Second: Second, Subsecond: Subsecond, OffsetHour: OffsetHour, OffsetMinute: OffsetMinute, OffsetSecond: OffsetSecond, Ignore: Ignore, UnixTimestampSecond: UnixTimestampSecond, UnixTimestampMillisecond: UnixTimestampMillisecond, UnixTimestampMicrosecond: UnixTimestampMicrosecond, UnixTimestampNanosecond: UnixTimestampNanosecond, UnixTimestamp: UnixTimestamp, End: End }.freeze
        private_constant :CLASSES

        deprecate_constant :MonthRepr, :Month, :WeekdayRepr, :Weekday, :WeekNumberRepr, :WeekNumber, :YearRepr, :YearRange, :Year, :Hour, :UnixTimestampPrecision, :UnixTimestamp
      end

      #--
      # SPDX-SnippetEnd
      #++
    end
  end
end
