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
    # SPDX-SnippetComment: UrlPatternOptions and its documentation from
    #   urlpattern 0.6.0 src/lib.rs:32-40
    #++

    class UrlPatternOptions < Data.define(:regex_syntax, :ignore_case)
      include HashByIdentity

      def self.default
        new(regex_syntax: RegexSyntax.default, ignore_case: false)
      end

      def debug
        Native.url_pattern_options_debug((_ = regex_syntax).__send__(:to_native), ignore_case)
      end

      def initialize(regex_syntax:, ignore_case:) # steep:ignore MethodParameterMismatch
        raise TypeError, "wrong argument type #{regex_syntax.class} (expected #{RegexSyntax})" unless regex_syntax.is_a?(RegexSyntax)

        super(regex_syntax:, ignore_case: Arguments.boolean(ignore_case)) # steep:ignore UnexpectedKeywordArgument
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
