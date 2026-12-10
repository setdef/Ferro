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
    # SPDX-SnippetComment: RegexSyntax and its documentation from urlpattern
    #   0.6.0 src/parser.rs:14-26
    #++

    class RegexSyntax
      include HashByIdentity

      private_class_method :new

      def initialize(name) # :nodoc:
        @name = name
        freeze
      end

      def self.default
        Rust
      end

      def debug
        @name.to_s
      end

      private def to_native
        @name.to_s
      end

      Rust = new(:Rust)

      EcmaScript = new(:EcmaScript)
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
