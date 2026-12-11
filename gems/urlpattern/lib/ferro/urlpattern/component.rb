# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

module Ferro
  module Urlpattern
    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: MIT
    # SPDX-SnippetCopyrightText: 2018-2021 the Deno authors
    # SPDX-SnippetComment: Component and its documentation from urlpattern
    #   0.6.0 src/component.rs:15-23
    #++

    class Component < Data.define(:pattern_string, :regexp, :group_name_list, :matcher, :has_regexp_group)
      include ByIdentity
      include DebugOnRegex

      def initialize(pattern_string:, regexp:, group_name_list:, matcher:, has_regexp_group:) # steep:ignore MethodParameterMismatch
        raise TypeError, "wrong argument type #{matcher.class} (expected #{Matcher})" unless matcher.is_a?(Matcher)

        names = group_name_list.to_ary.map { |name| Arguments.text!(name) }.freeze
        fields = {
pattern_string: Arguments.text!(pattern_string),
regexp: Arguments.regexp(regexp),
group_name_list: names,
matcher:,
has_regexp_group: Arguments.boolean(has_regexp_group),
}
        super(**fields)
      end

      def regexp
        super || raise(Error::RegExp.new(nil))
      end

      def debug
        debug_when_regex { Native.component_debug(to_native) }
      end

      def self.from_native(parts)
        pattern_string, regexp, group_name_list, matcher, has_regexp_group = parts
        new(pattern_string:, regexp:, group_name_list:, matcher: Matcher.__send__(:from_native, matcher), has_regexp_group:)
      end
      private_class_method :from_native

      private def regexps
        Arguments.regexps_of(self)
      end

      private def to_native
        [pattern_string, to_h.fetch(:regexp), group_name_list, matcher.__send__(:to_native), has_regexp_group]
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
