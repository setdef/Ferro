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

      def self.text_or_nil(value)
        object = _ = value
        object.nil? ? nil : typed(::String, object)
      end

      def self.texts(fields)
        fields.transform_values { |value| typed(::String, value) }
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

      UNEXPECTED_VALUES = {
        Bool: :boolean,
        Unsigned: ::Integer,
        Signed: ::Integer,
        Float: ::Float,
        Char: ::String,
        Str: ::String,
        Bytes: ::String,
        Other: ::String,
      }.freeze

      UNEXPECTED_KINDS = %i[
        Unit Option NewtypeStruct Seq Map Enum UnitVariant NewtypeVariant TupleVariant StructVariant
      ].freeze

      def self.unexpected(value)
        case value
        when ::Symbol then unexpected_variant(value, nil, false)
        when ::Hash
          raise ArgumentError, "an Unexpected that holds a value is a Hash of one pair, not #{value.size}" unless value.size == 1

          name, held = value.first
          unexpected_variant(typed(::Symbol, name), held, true)
        else raise TypeError, "no implicit conversion of #{shown(value)} into Unexpected"
        end
      end

      def self.unexpected_variant(name, held, holds)
        type = UNEXPECTED_VALUES[name]
        unless type || UNEXPECTED_KINDS.include?(name)
          raise ArgumentError, "no variant #{name} in serde's Unexpected: #{[*UNEXPECTED_VALUES.keys, *UNEXPECTED_KINDS].join(', ')}"
        end
        raise ArgumentError, "Unexpected::#{name} holds a value: give {#{name}: value}" if type && !holds
        raise ArgumentError, "Unexpected::#{name} holds no value: give :#{name}" if holds && !type
        return [name, nil] unless type

        held = type.is_a?(::Class) ? typed(type, held) : boolean(held)
        [name, (held.is_a?(::String) && name == :Bytes) ? held.bytes : held]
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
      private_class_method :pair, :range, :unexpected_variant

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
