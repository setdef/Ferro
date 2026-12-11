# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

module Ferro
  module Urlpattern
    module Quirks
      #--
      # SPDX-SnippetBegin
      # SPDX-License-Identifier: MIT
      # SPDX-SnippetCopyrightText: 2018-2021 the Deno authors
      # SPDX-SnippetComment: the functions of urlpattern 0.6.0's quirks module,
      #   src/quirks.rs:9-11, 45-82, 207-341
      #++

      Error = Urlpattern::Error

      Component = Urlpattern::Component

      def self.process_construct_pattern_input(input, base_url)
        parts = Native.quirks_process_construct_pattern_input(StringOrInit.__send__(:checked, input).__send__(:to_native), Arguments.text(base_url))
        Urlpattern::UrlPatternInit.__send__(:from_native, parts)
      end

      def self.parse_pattern(regexp, init, options)
        init_parts, syntax, ignore_case = Arguments.parse_input(init, options)
        UrlPattern.__send__(:from_native, Native.quirks_parse_pattern(Arguments.regexp_class(_ = regexp), init_parts, syntax, ignore_case))
      end

      def self.parse_pattern_as_lib(regexp, init, options)
        init_parts, syntax, ignore_case = Arguments.parse_input(init, options)
        native, components = Native.quirks_parse_pattern_as_lib(Arguments.regexp_class(_ = regexp), init_parts, syntax, ignore_case)
        Urlpattern::UrlPattern.__send__(:from_native, native, components)
      end

      def self.process_match_input(input, base_url_str)
        found = Native.quirks_process_match_input(StringOrInit.__send__(:checked, input).__send__(:to_native), Arguments.text(base_url_str))
        return if found.nil?

        match_input, (given, base) = found
        [Urlpattern::UrlPatternMatchInput.__send__(:from_native, match_input), [StringOrInit.__send__(:from_native, given), base]]
      end

      def self.parse_match_input(input)
        unless input.is_a?(Urlpattern::UrlPatternMatchInput)
          raise TypeError, "wrong argument type #{input.class} (expected #{Urlpattern::UrlPatternMatchInput})"
        end

        parts = Native.quirks_parse_match_input((_ = input).__send__(:to_native))
        parts && MatchInput.__send__(:from_native, parts)
      end

      #--
      # SPDX-SnippetEnd
      #++
    end
  end
end
