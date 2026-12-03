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

      def self.typed(type, value)
        object = _ = value
        return object if type === object

        raise TypeError, "no implicit conversion of #{shown(value)} into #{type}"
      end

      def self.boolean(value)
        object = _ = value
        return object if true.equal?(object) || false.equal?(object)

        raise TypeError, "no implicit conversion of #{shown(value)} into true or false"
      end

      def self.shown(value)
        object = _ = value
        case object
        when nil, true, false then object.inspect
        else object.class
        end
      end
    end
  end
end
