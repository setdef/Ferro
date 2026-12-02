# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: Apache-2.0
#++

module Ferro
  module Kdl
    module Arguments # :nodoc:
      def self.error(input, fields)
        input = -input
        diagnostics = fields.map do |message, label, help, severity, offset, length|
          KdlDiagnostic.new(input:, span: offset...(offset + length), message: frozen(message), label: frozen(label),
            help: frozen(help), severity:)
        end
        KdlError.new(input:, diagnostics:)
      end

      def self.frozen(text)
        text && -text
      end
    end
  end
end
