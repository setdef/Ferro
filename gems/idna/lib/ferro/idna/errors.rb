# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

module Ferro
  module Idna
    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: MIT OR Apache-2.0
    # SPDX-SnippetCopyrightText: 2013-2025 The rust-url developers
    # SPDX-SnippetComment: Errors and its Display text from idna 1.1.0
    #   src/lib.rs:63-84
    #++

    class Errors < StandardError
      def self.default
        new
      end

      def initialize(message = nil)
        super(message || "Errors")
      end

      def debug
        Native.errors_debug
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
