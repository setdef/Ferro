# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require "ferro/url"
require_relative "urlpattern/version"
require "ferro/urlpattern/ferro_urlpattern"
require_relative "urlpattern/internal/identity"
require_relative "urlpattern/internal/arguments"
require_relative "urlpattern/internal/data_members"
require_relative "urlpattern/internal/not_clone"
require_relative "urlpattern/internal/debug_on_regex"
require_relative "urlpattern/error"
require_relative "urlpattern/regex_syntax"
require_relative "urlpattern/quirks/ecma_regexp"
require_relative "urlpattern/regexp"
require_relative "urlpattern/part_type"
require_relative "urlpattern/part_modifier"
require_relative "urlpattern/options"
require_relative "urlpattern/part"
require_relative "urlpattern/url_pattern_options"
require_relative "urlpattern/url_pattern_init"
require_relative "urlpattern/matcher"
require_relative "urlpattern/component"
require_relative "urlpattern/url_pattern_match_input"
require_relative "urlpattern/url_pattern_result"
require_relative "urlpattern/url_pattern"
require_relative "urlpattern/quirks/url_pattern_init"
require_relative "urlpattern/quirks/string_or_init"
require_relative "urlpattern/quirks/match_input"
require_relative "urlpattern/quirks/matcher"
require_relative "urlpattern/quirks/url_pattern_component"
require_relative "urlpattern/quirks/url_pattern"
require_relative "urlpattern/quirks"

module Ferro
  module Urlpattern
    private_constant :Native

    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: MIT
    # SPDX-SnippetCopyrightText: 2018-2021 the Deno authors
    # SPDX-SnippetComment: FULL_WILDCARD_REGEXP_VALUE, parse_pattern_string,
    #   and their documentation from urlpattern 0.6.0 src/parser.rs:11-12,
    #   368-448
    #++

    FULL_WILDCARD_REGEXP_VALUE = -Native.full_wildcard_regexp_value

    def self.parse_pattern_string(input, options, encoding_callback = nil, &block)
      raise TypeError, "wrong argument type #{options.class} (expected #{Options})" unless options.is_a?(Options)

      encode = Arguments.closure("encoding_callback", encoding_callback, block)
      parts = Native.parse_pattern_string(Arguments.text!(input), (_ = options).__send__(:to_native), -> (text) { Arguments.text!(encode.call(text)) })
      parts.map { |part| (_ = Part).__send__(:from_native, part) }
    end

    #--
    # SPDX-SnippetEnd
    #++

    DataMembers.resolve
    private_constant :DataMembers
  end
end
