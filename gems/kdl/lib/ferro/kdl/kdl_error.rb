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
        @input = -Arguments.typed(::String, input)
        diagnostics = Arguments.typed(::Array, diagnostics)
        diagnostics.each { |diagnostic| Arguments.typed(KdlDiagnostic, diagnostic) }
        @diagnostics = diagnostics.dup.freeze
      end

      def debug
        Native.error_debug(input, diagnostics.map { |diagnostic| Arguments.diagnostic_fields(diagnostic) })
      end

      def ==(other)
        other.is_a?(KdlError) && input == other.input && diagnostics == other.diagnostics
      end

      def code
        Diagnosis.of_error(self).code
      end

      def severity
        Diagnosis.of_error(self).severity
      end

      def help
        Diagnosis.of_error(self).help
      end

      def url
        Diagnosis.of_error(self).url
      end

      def source_code
        Diagnosis.of_error(self).source_code
      end

      def labels
        Diagnosis.of_error(self).labels
      end

      def related
        Diagnosis.of_error(self).related
      end

      def diagnostic_source
        Diagnosis.of_error(self).diagnostic_source
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
