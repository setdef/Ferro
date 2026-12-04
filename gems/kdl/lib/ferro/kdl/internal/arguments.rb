# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: Apache-2.0
#++

module Ferro
  module Kdl
    module Arguments # :nodoc:
      OFFSET_AND_LENGTH = 0
      EXCLUSIVE_RANGE = 1
      INCLUSIVE_RANGE = 2

      def self.error(input, fields)
        input = -input
        KdlError.new(input:, diagnostics: fields.map { |diagnostic| diagnostic(input, diagnostic) })
      end

      def self.diagnostic(input, fields)
        message, label, help, severity, offset, length = fields
        KdlDiagnostic.new(input:, span: offset...(offset + length), message: frozen(message), label: frozen(label),
          help: frozen(help), severity:)
      end

      def self.diagnostic_fields(diagnostic)
        first, second, shape = span(diagnostic.span)
        input = typed(::String, diagnostic.input)
        severity = typed(::Symbol, diagnostic.severity).name
        [input, first, second, shape, diagnostic.message, diagnostic.label, diagnostic.help, severity]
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

      def self.closure(name, callable, block)
        raise ArgumentError, "give #{name} or a block, not both" if callable && block

        closure = _ = callable || block
        raise ArgumentError, "give #{name} or a block" if closure.nil?
        raise TypeError, "wrong argument type #{closure.class} (expected a callable)" unless closure.respond_to?(:call)

        closure
      end

      def self.span(value)
        case value
        when ::Integer then [value, 0, OFFSET_AND_LENGTH]
        when ::Array then pair(value)
        when ::Range then range(value)
        else raise TypeError, "no implicit conversion of #{shown(value)} into SourceSpan"
        end
      end

      def self.pair(value)
        raise ArgumentError, "a span as an Array takes an offset and a length, not #{value.size} items" unless value.size == 2

        offset, length = value
        [typed(::Integer, offset), typed(::Integer, length), OFFSET_AND_LENGTH]
      end

      def self.range(value)
        first = _ = value.begin
        last = _ = value.end
        raise TypeError, "a span as a Range has both ends, not #{value}" if first.nil? || last.nil?

        [typed(::Integer, first), typed(::Integer, last), value.exclude_end? ? EXCLUSIVE_RANGE : INCLUSIVE_RANGE]
      end
      private_class_method :pair, :range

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
