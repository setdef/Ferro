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
    # SPDX-SnippetComment: the RegExp impl for regex::Regex from urlpattern
    #   0.6.0 src/regexp.rs:23-47
    #++

    module RegExp
      refine String.singleton_class do
        def syntax
          RegexSyntax.const_get(Native.regex_syntax, false)
        end

        def parse(pattern, flags, force_eval)
          parsed = Native.regex_parse(Arguments.text!(pattern), Arguments.text!(flags), Arguments.boolean(force_eval))
          raise Error, "<regex::Regex as urlpattern::regexp::RegExp>::parse returned Err(())" unless parsed

          (_ = self).new(parsed)
        end
      end

      refine String do
        def matches(text)
          Native.regex_matches(Arguments.text!(self), Arguments.text!(text))
        end

        def pattern_string
          Native.regex_pattern_string(Arguments.text!(self))
        end
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
