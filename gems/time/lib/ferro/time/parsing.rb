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
    # SPDX-SnippetComment: Parsed, its methods, and their docs from time 0.3.55
    #   src/parsing/parsed.rs and src/parsing/mod.rs
    #++

    module Parsing
      class Parsed
        def self.default
          new
        end

        def self.parse_literal(input, literal)
          Native.parsed_parse_literal(input, literal)
        end

        def parse_item(input, item)
          check_frozen
          Native.parsed_parse_items(self, input, [:item, Arguments.encode_item(Arguments.any_item(_ = item))])
        end

        def parse_items(input, items)
          check_frozen
          raise TypeError, "no implicit conversion of #{items.class} into Array" unless items.is_a?(Array)

          Native.parsed_parse_items(self, input, Arguments.items_description(items))
        end

        def parse_component(input, component)
          check_frozen
          encoded = [2, (_ = Arguments.component(component)).__send__(:encode)]
          Native.parsed_parse_component(self, input, [:item, encoded])
        end

        def debug
          Native.parsed_debug(self)
        end

        private def check_frozen
          raise FrozenError.new("can't modify frozen #{self.class}: #{inspect}", receiver: self) if frozen?
        end

        def year
          Native.parsed_year(self)
        end

        def year_last_two
          Native.parsed_year_last_two(self)
        end

        def iso_year
          Native.parsed_iso_year(self)
        end

        def iso_year_last_two
          Native.parsed_iso_year_last_two(self)
        end

        def month
          value = Native.parsed_month(self)
          Arguments.month_of(value) if value
        end

        def sunday_week_number
          Native.parsed_sunday_week_number(self)
        end

        def monday_week_number
          Native.parsed_monday_week_number(self)
        end

        def iso_week_number
          Native.parsed_iso_week_number(self)
        end

        def weekday
          value = Native.parsed_weekday(self)
          Arguments.weekday_of(value) if value
        end

        def ordinal
          Native.parsed_ordinal(self)
        end

        def day
          Native.parsed_day(self)
        end

        def hour_24
          Native.parsed_hour_24(self)
        end

        def hour_12
          Native.parsed_hour_12(self)
        end

        def hour_12_is_pm
          Native.parsed_hour_12_is_pm(self)
        end

        def minute
          Native.parsed_minute(self)
        end

        def second
          Native.parsed_second(self)
        end

        def subsecond
          Native.parsed_subsecond(self)
        end

        def offset_hour
          Native.parsed_offset_hour(self)
        end

        def offset_minute_signed
          Native.parsed_offset_minute_signed(self)
        end

        def offset_second_signed
          Native.parsed_offset_second_signed(self)
        end

        def unix_timestamp_nanos
          Native.parsed_unix_timestamp_nanos(self)
        end

        def year_century
          Native.parsed_year_century(self)
        end

        def year_century_is_negative
          Native.parsed_year_century_is_negative(self)
        end

        def iso_year_century
          Native.parsed_iso_year_century(self)
        end

        def iso_year_century_is_negative
          Native.parsed_iso_year_century_is_negative(self)
        end

        def set_year(value)
          check_frozen
          Native.parsed_set_year(self, value)
        end

        def set_year_last_two(value)
          check_frozen
          Native.parsed_set_year_last_two(self, value)
        end

        def set_iso_year(value)
          check_frozen
          Native.parsed_set_iso_year(self, value)
        end

        def set_iso_year_last_two(value)
          check_frozen
          Native.parsed_set_iso_year_last_two(self, value)
        end

        def set_month(value)
          check_frozen
          Native.parsed_set_month(self, Arguments.month(value))
        end

        def set_sunday_week_number(value)
          check_frozen
          Native.parsed_set_sunday_week_number(self, value)
        end

        def set_monday_week_number(value)
          check_frozen
          Native.parsed_set_monday_week_number(self, value)
        end

        def set_iso_week_number(value)
          check_frozen
          Native.parsed_set_iso_week_number(self, value)
        end

        def set_weekday(value)
          check_frozen
          Native.parsed_set_weekday(self, Arguments.weekday(value))
        end

        def set_ordinal(value)
          check_frozen
          Native.parsed_set_ordinal(self, value)
        end

        def set_day(value)
          check_frozen
          Native.parsed_set_day(self, value)
        end

        def set_hour_24(value)
          check_frozen
          Native.parsed_set_hour_24(self, value)
        end

        def set_hour_12(value)
          check_frozen
          Native.parsed_set_hour_12(self, value)
        end

        def set_hour_12_is_pm(value)
          check_frozen
          Native.parsed_set_hour_12_is_pm(self, Arguments.flag(value))
        end

        def set_minute(value)
          check_frozen
          Native.parsed_set_minute(self, value)
        end

        def set_second(value)
          check_frozen
          Native.parsed_set_second(self, value)
        end

        def set_subsecond(value)
          check_frozen
          Native.parsed_set_subsecond(self, value)
        end

        def set_offset_hour(value)
          check_frozen
          Native.parsed_set_offset_hour(self, value)
        end

        def set_offset_minute_signed(value)
          check_frozen
          Native.parsed_set_offset_minute_signed(self, value)
        end

        def set_offset_second_signed(value)
          check_frozen
          Native.parsed_set_offset_second_signed(self, value)
        end

        def set_unix_timestamp_nanos(value)
          check_frozen
          Native.parsed_set_unix_timestamp_nanos(self, value)
        end

        def set_year_century(value, is_negative)
          check_frozen
          Native.parsed_set_year_century(self, value, Arguments.flag(is_negative))
        end

        def set_iso_year_century(value, is_negative)
          check_frozen
          Native.parsed_set_iso_year_century(self, value, Arguments.flag(is_negative))
        end

        def with_year(value)
          Native.parsed_with_year(self, value)
        end

        def with_year_last_two(value)
          Native.parsed_with_year_last_two(self, value)
        end

        def with_iso_year(value)
          Native.parsed_with_iso_year(self, value)
        end

        def with_iso_year_last_two(value)
          Native.parsed_with_iso_year_last_two(self, value)
        end

        def with_month(value)
          Native.parsed_with_month(self, Arguments.month(value))
        end

        def with_sunday_week_number(value)
          Native.parsed_with_sunday_week_number(self, value)
        end

        def with_monday_week_number(value)
          Native.parsed_with_monday_week_number(self, value)
        end

        def with_iso_week_number(value)
          Native.parsed_with_iso_week_number(self, value)
        end

        def with_weekday(value)
          Native.parsed_with_weekday(self, Arguments.weekday(value))
        end

        def with_ordinal(value)
          Native.parsed_with_ordinal(self, value)
        end

        def with_day(value)
          Native.parsed_with_day(self, value)
        end

        def with_hour_24(value)
          Native.parsed_with_hour_24(self, value)
        end

        def with_hour_12(value)
          Native.parsed_with_hour_12(self, value)
        end

        def with_hour_12_is_pm(value)
          Native.parsed_with_hour_12_is_pm(self, Arguments.flag(value))
        end

        def with_minute(value)
          Native.parsed_with_minute(self, value)
        end

        def with_second(value)
          Native.parsed_with_second(self, value)
        end

        def with_subsecond(value)
          Native.parsed_with_subsecond(self, value)
        end

        def with_offset_hour(value)
          Native.parsed_with_offset_hour(self, value)
        end

        def with_offset_minute_signed(value)
          Native.parsed_with_offset_minute_signed(self, value)
        end

        def with_offset_second_signed(value)
          Native.parsed_with_offset_second_signed(self, value)
        end

        def with_unix_timestamp_nanos(value)
          Native.parsed_with_unix_timestamp_nanos(self, value)
        end

        def with_year_century(value, is_negative)
          Native.parsed_with_year_century(self, value, Arguments.flag(is_negative))
        end

        def with_iso_year_century(value, is_negative)
          Native.parsed_with_iso_year_century(self, value, Arguments.flag(is_negative))
        end
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
