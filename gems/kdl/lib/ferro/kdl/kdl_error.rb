# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: Apache-2.0
#++

module Ferro
  module Kdl
    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: Apache-2.0
    # SPDX-SnippetCopyrightText: 2020 Kat Marchán
    # SPDX-SnippetComment: KdlError, its field docs, and its Display text
    #   from kdl 6.7.1 src/error.rs:9-50
    #++

    class KdlError < StandardError
      attr_reader :input, :diagnostics

      def initialize(input:, diagnostics:)
        super("Failed to parse KDL document")
        @input = -input
        @diagnostics = diagnostics.dup.freeze
      end

      def debug
        Native.error_debug(input, diagnostics.map { |diagnostic| Arguments.diagnostic_fields(diagnostic) })
      end

      def ==(other)
        other.is_a?(KdlError) && input == other.input && diagnostics == other.diagnostics
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
