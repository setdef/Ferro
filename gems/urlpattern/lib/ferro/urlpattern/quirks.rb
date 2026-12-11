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
      #   src/quirks.rs:45-82
      #++

      def self.process_construct_pattern_input(input, base_url)
        parts = Native.quirks_process_construct_pattern_input(StringOrInit.__send__(:checked, input).__send__(:to_native), Arguments.text(base_url))
        Urlpattern::UrlPatternInit.__send__(:from_native, parts)
      end

      #--
      # SPDX-SnippetEnd
      #++
    end
  end
end
