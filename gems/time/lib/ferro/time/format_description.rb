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
    # SPDX-SnippetComment: the format description parser and its docs from
    #   time 0.3.55 src/format_description/mod.rs and
    #   src/format_description/parse/mod.rs
    #++

    module FormatDescription
      def self.parse_borrowed(version, input)
        return Native.format_description_parse(version, false, input) unless [1, 2].include?(version)

        Native.format_description_items(version, input).map { |item| Arguments.decode_borrowed(item) }
      end

      def self.parse(input)
        warn("Ferro::Time::FormatDescription.parse is deprecated: use `parse_borrowed` with the appropriate version for clarity",
          uplevel: 1, category: :deprecated)
        Native.format_description_items(1, input).map { |item| Arguments.decode_borrowed(item) }
      end

      def self.parse_owned(version, input)
        return Native.format_description_parse(version, true, input) unless [1, 2].include?(version)

        Arguments.decode_owned(Native.format_description_item(version, input))
      end

      def self.parse_strftime_borrowed(input)
        Native.format_description_strftime_items(input).map { |item| Arguments.decode_borrowed(item) }
      end

      def self.parse_strftime_owned(input)
        Arguments.decode_owned(Native.format_description_strftime_item(input))
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
