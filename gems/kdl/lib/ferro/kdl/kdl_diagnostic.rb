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
    # SPDX-SnippetComment: KdlDiagnostic, its field docs, and its Display
    #   text from kdl 6.7.1 src/error.rs:64-96
    #++

    class KdlDiagnostic < Data.define(:input, :span, :message, :label, :help, :severity)
      include HashByIdentity

      def initialize(input:, span:, message:, label:, help:, severity:) # steep:ignore MethodParameterMismatch
        Arguments.span(span)
        fields = {
          input: Arguments.typed(::String, input),
          span:,
          message: Arguments.text_or_nil(message),
          label: Arguments.text_or_nil(label),
          help: Arguments.text_or_nil(help),
          severity: Arguments.typed(::Symbol, severity),
        }
        super(**fields)
      end

      def self.help(diagnostic)
        Diagnosis.of_diagnostic(Arguments.typed(KdlDiagnostic, diagnostic)).help
      end

      def self.severity(diagnostic)
        Diagnosis.of_diagnostic(Arguments.typed(KdlDiagnostic, diagnostic)).severity
      end

      def to_s
        message || "Unexpected error"
      end

      def debug
        Native.diagnostic_debug(Arguments.diagnostic_fields(self))
      end

      def description
        warn("#{self.class}#description is deprecated: use the Display impl or to_string()", uplevel: 1, category: :deprecated)
        std_answers.first
      end

      def source
        std_answers[1]
      end

      def cause
        warn("#{self.class}#cause is deprecated: replaced by Error::source, which can support downcasting", uplevel: 1,
          category: :deprecated)
        std_answers[2]
      end

      def code
        Diagnosis.of_diagnostic(self).code
      end

      def url
        Diagnosis.of_diagnostic(self).url
      end

      def source_code
        Diagnosis.of_diagnostic(self).source_code
      end

      def labels
        Diagnosis.of_diagnostic(self).labels
      end

      def related
        Diagnosis.of_diagnostic(self).related
      end

      def diagnostic_source
        Diagnosis.of_diagnostic(self).diagnostic_source
      end

      private def std_answers
        Native.kdl_diagnostic_std(Arguments.diagnostic_fields(self))
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
