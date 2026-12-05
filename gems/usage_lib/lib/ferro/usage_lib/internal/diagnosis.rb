# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT
#++

module Ferro
  module UsageLib
    class Diagnosis < Data.define(:message, :code, :severity, :help, :url, :source, :spans, :diagnostics, :diagnostic_source, :std) # :nodoc:
      def self.read(answers)
        message, code, severity, help, url, source, spans, diagnostics, diagnostic_source, std = answers
        new(message: Arguments.freeze_string(message), code: frozen(code), severity:, help: frozen(help), url: frozen(url),
          source:, spans:, diagnostics:, diagnostic_source:, std:)
      end

      def self.frozen(text)
        text && Arguments.freeze_string(text)
      end

      def source_code
        return Diagnosis.frozen(source) unless source.is_a?(Array)

        _, name, text = source
        Miette::NamedSource.new(name, text)
      end

      def labels
        spans&.map do |label, offset, length, primary|
          # @type var labeled: Error::UsageErr::labeled_span
          labeled = { label: Diagnosis.frozen(label), span: offset...(offset + length), primary: }
          labeled
        end&.each
      end

      def related
        diagnostics&.map { |answers| Diagnosis.read(answers).report }&.each
      end

      def source_report
        diagnostic_source && Diagnosis.read(diagnostic_source).report
      end

      def report
        { message:, code:, severity:, help:, url:, source_code:, labels:, related:, diagnostic_source: source_report }
      end
    end

    private_constant :Diagnosis
  end
end
