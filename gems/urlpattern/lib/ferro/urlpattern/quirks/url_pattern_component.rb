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
      # SPDX-SnippetComment: quirks::UrlPatternComponent and its From impl
      #   from urlpattern 0.6.0 src/quirks.rs:97-119
      #++

      class UrlPatternComponent < Data.define(:pattern_string, :regexp_string, :matcher, :group_name_list)
        include HashByIdentity

        def self.from(component)
          raise TypeError, "wrong argument type #{component.class} (expected #{Component})" unless component.is_a?(Component)

          kind = Arguments.regexp_kind(Arguments.regexps_of(component))
          _ = from_native(Native.quirks_component_from(kind, component.__send__(:to_native)))
        end

        def self.from_native(parts)
          pattern_string, regexp_string, matcher, group_name_list = parts
          new(pattern_string:, regexp_string:, matcher: Matcher.__send__(:from_native, matcher), group_name_list:)
        end
        private_class_method :from_native

        def initialize(pattern_string:, regexp_string:, matcher:, group_name_list:) # steep:ignore MethodParameterMismatch
          raise TypeError, "wrong argument type #{matcher.class} (expected #{Matcher})" unless matcher.is_a?(Matcher)

          fields = {
            pattern_string: Arguments.text!(pattern_string),
            regexp_string: Arguments.text!(regexp_string),
            matcher:,
            group_name_list: group_name_list.to_ary.map { |name| Arguments.text!(name) }.freeze,
          }
          super(**fields)
        end

        def debug
          Native.quirks_component_debug(to_native)
        end

        private def to_native
          [pattern_string, regexp_string, matcher.__send__(:to_native), group_name_list]
        end
      end

      #--
      # SPDX-SnippetEnd
      #++
    end
  end
end
