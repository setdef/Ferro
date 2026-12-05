# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: Apache-2.0
#++

module Ferro
  module Kdl
    class Diagnosis < Data.define(:code, :severity, :help, :url, :text, :spans, :diagnostics, :source) # :nodoc:
      def self.of_error(error)
        read(Native.error_answers(error.input, error.diagnostics.map { |diagnostic| Arguments.diagnostic_fields(diagnostic) }))
      end

      def self.of_diagnostic(diagnostic)
        read(Native.diagnostic_answers(Arguments.diagnostic_fields(diagnostic)))
      end

      def self.read(answers)
        code, severity, help, url, text, spans, diagnostics, source = answers
        new(code: Arguments.frozen(code), severity:, help: Arguments.frozen(help), url: Arguments.frozen(url),
          text: Arguments.frozen(text), spans:, diagnostics:, source:)
      end

      def source_code
        text
      end

      def labels
        spans&.map do |label, offset, length, primary|
          # @type var labeled: KdlDiagnostic::labeled_span
          labeled = { label: Arguments.frozen(label), span: offset...(offset + length), primary: }
          labeled
        end&.each
      end

      def related
        diagnostics&.map { |input, fields| Arguments.diagnostic(-input, fields) }&.each
      end

      def diagnostic_source
        input, fields = source
        input && fields && Arguments.diagnostic(-input, fields)
      end
    end

    private_constant :Diagnosis
  end
end
