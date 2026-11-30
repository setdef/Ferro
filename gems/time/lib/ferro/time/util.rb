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
    # SPDX-SnippetComment: time 0.3.55's util module and its docs (src/util.rs,
    #   and time-core 0.1.9 src/util.rs, which it re-exports)
    #++

    module Util
      def self.is_leap_year(year)
        Native.util_is_leap_year(year)
      end

      def self.days_in_year(year)
        Native.util_days_in_year(year)
      end

      def self.weeks_in_year(year)
        Native.util_weeks_in_year(year)
      end

      def self.days_in_month(month, year)
        Native.util_days_in_month(Arguments.month(month), year)
      end

      def self.days_in_year_month(year, month)
        warn("Ferro::Time::Util.days_in_year_month is deprecated: use `days_in_month` or `Month::length` instead",
          uplevel: 1, category: :deprecated)
        Native.util_days_in_year_month(year, Arguments.month(month))
      end

      def self.refresh_tz
        Native.util_refresh_tz
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
