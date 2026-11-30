# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

module Ferro
  module Url
    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: MIT OR Apache-2.0
    # SPDX-SnippetCopyrightText: 2013-2025 The rust-url developers
    # SPDX-SnippetComment: UrlQuery and its docs from url 2.5.9
    #   src/lib.rs:3193-3230
    #++

    class UrlQuery
      private_class_method :new

      def initialize(url) # :nodoc:
        @url = url
        freeze
      end

      private attr_reader :url # :nodoc:
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
