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
      # SPDX-SnippetComment: EcmaRegexp and its RegExp methods from urlpattern
      #   0.6.0 src/quirks.rs:178-205
      #++

      class EcmaRegexp
        private_class_method :new

        def self.syntax
          RegexSyntax.const_get(Native.ecma_syntax, false)
        end

        def self.parse(pattern, flags, force_eval)
          parsed = Native.ecma_parse(self, Arguments.text!(pattern), Arguments.text!(flags), Arguments.boolean(force_eval))
          raise Error, "urlpattern::quirks::EcmaRegexp::parse returned Err(())" unless parsed

          _ = parsed
        end

        def matches(text)
          Native.ecma_matches(self, Arguments.text!(text))
        end

        def pattern_string
          Native.ecma_pattern_string(self)
        end
      end

      #--
      # SPDX-SnippetEnd
      #++
    end
  end
end
