# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

module Ferro
  module UsageLib
    module ErrorVariant # :nodoc: all
      private def variant_class
        return self if instance_variable_defined?(:@named_fields) || !superclass.is_a?(ErrorVariant)

        (_ = superclass).__send__(:variant_class)
      end

      private def field_kinds
        return (_ = variant_class).__send__(:field_kinds) unless variant_class.equal?(self)

        @field_kinds ||= {} #: Hash[Symbol, Symbol]
      end

      private def named_fields?
        return (_ = variant_class).__send__(:named_fields?) unless variant_class.equal?(self)

        @named_fields == true
      end

      private def own(source, *names)
        # A method of a private module the class includes is no entry in
        # `ri` or the HTML reference, which list a method under the class
        # whose signature declares it, and RBS parity refuses a signature
        # for a method the class only inherits. So the class defines its own
        # copy.
        names.each { |name| define_method(name, source.instance_method(name)) }
      end

      private def struct_fields(**kinds)
        own(StructMethods, :deconstruct_keys)
        @named_fields = true
        @field_kinds = kinds.freeze
        kinds.each_key { |name| define_method(name) { (_ = self).instance_variable_get(:@fields).fetch(name) } }
      end

      private def tuple_fields(*kinds)
        own(TupleMethods, :deconstruct, :to_a)
        @named_fields = false
        @field_kinds = kinds.each_with_index.to_h { |kind, at| [:"field#{at}", kind] }.freeze
      end

      private def from_native(message, debug, fields)
        error = allocate
        report = kept = nil
        values = field_kinds.each_value.zip(fields).map do |kind, field|
          # A field with no Ruby value reads nil, and the native layer sends
          # what the error's Diagnostic methods answered in its place, for an
          # error it cannot rebuild, with a native object that keeps the
          # error for another gem's Rust.
          if kind == :none && field
            _, report, kept = _ = field
            next
          end
          ErrorVariant.decode(kind, (_ = field))
        end
        error.__send__(:hold, field_kinds.keys.zip(values).to_h, debug, report, kept)
        Exception.instance_method(:initialize).bind_call(error, message)
        error
      end

      def self.decode(kind, field)
        parts = _ = field
        case kind
        when :span then Miette::SourceSpan.__send__(:from_native, parts)
        when :named then Miette::NamedSource.new(parts[1], parts[2])
        when :io then io_error(parts[1], parts[2])
        when :miette, :enum_parse then Arguments.failure(parts.drop(1))
        when :names, :bytes then parts[1]
        when :path then parts[1].force_encoding(Encoding.find("filesystem")).freeze
        else parts
        end
      end

      def self.io_error(code, text)
        return (_ = SystemCallError).new(nil, code) if code && !Gem.win_platform?

        IOError.new(text).tap { |error| error.instance_variable_set(:@raw_os_error, code) }
      end

      def self.check(kind, value)
        value = _ = value
        expected = {
          text: String,
          int: Integer,
          names: Array,
          bytes: String,
          path: String,
          span: Miette::SourceSpan,
          named: Miette::NamedSource,
          miette: Miette::MietteError,
          enum_parse: Error::EnumParseError,
        }.fetch(kind, NilClass)
        if kind == :io
          return value if value.is_a?(SystemCallError) || value.is_a?(IOError)

          expected = "SystemCallError or IOError"
        elsif value.is_a?(expected)
          return Arguments.strings(value).freeze if kind == :names
          return Arguments.frozen_string(value) if kind == :text
          return Arguments.freeze_string(Arguments.binary(value)) if kind == :bytes
          return path_string(value) if kind == :path

          return value
        end
        raise TypeError, "wrong argument type #{value.class} (expected #{expected})"
      end

      def self.path_string(value)
        # A binary String is tagged with the filesystem's encoding and any
        # other is transcoded to it, so the bytes of a name that is not valid
        # in that encoding stay.
        fs = _ = Encoding.find("filesystem")
        return Arguments.freeze_string(Arguments.binary(value).force_encoding(fs)) if value.encoding == Encoding::BINARY

        Arguments.freeze_string(value.encode(fs))
      end

      def self.held(answer)
        return unless answer

        kind, text = answer
        return Miette::MietteError.new(text) if kind == :miette

        raise Error, "usage-lib answered an error the gem has no Ruby value for: #{text}"
      end

      def self.encode(kind, value)
        value = _ = value
        case kind
        when :span then [:span, value.offset, value.len]
        when :named then [:named, value.name, value.inner]
        when :io then encode_io(value)
        when :miette, :enum_parse then [:error, Arguments.path_of((_ = value.class).__send__(:variant_class)), value.__send__(:native_fields)]
        when :names then [kind, value]
        when :bytes, :path then [kind, value.bytes]
        else value
        end
      end

      def self.encode_io(value)
        if value.is_a?(SystemCallError)
          [:io, value.errno, value.message]
        else
          [:io, value.instance_variable_get(:@raw_os_error), value.message]
        end
      end

      module Methods
        def self.included(base)
          base.__send__(:own, self, :debug, :description, :source)
        end

        def initialize
          build({})
        end

        private def build(given)
          klass = (_ = self.class).__send__(:variant_class)
          kinds = klass.__send__(:field_kinds)
          fields = kinds.to_h { |name, kind| [name, ErrorVariant.check(kind, given.fetch(name))] }
          native = kinds.map { |name, kind| ErrorVariant.encode(kind, fields.fetch(name)) }
          texts = Native.error_texts(Arguments.path_of(klass), native)
          raise TypeError, "#{klass} has no Rust value for these fields" unless texts

          hold(fields, texts.fetch(1))
          Exception.instance_method(:initialize).bind_call(self, texts.fetch(0))
        end

        def debug
          @debug
        end

        def description
          warn("#{self.class}#description is deprecated: use the Display impl or to_string()", uplevel: 1, category: :deprecated)
          std_answers.first
        end

        def source
          ErrorVariant.held(std_answers[1])
        end

        private def std_answers
          return Native.error_std(Arguments.path_of((_ = self.class).__send__(:variant_class)), native_fields) unless @report

          # An error the native layer cannot rebuild kept what std's `Error`
          # answered when it raised it.
          description, source = Diagnosis.read(@report).std
          [description, source && [:other, source]]
        end

        private def kept
          @kept
        end

        private def native_fields
          (_ = self.class).__send__(:field_kinds).map { |name, kind| ErrorVariant.encode(kind, @fields.fetch(name)) }
        end

        private def hold(fields, debug, report = nil, kept = nil)
          @fields = fields.freeze
          @debug = debug.freeze
          @report = report
          @kept = kept
        end
      end

      module StructMethods
        def deconstruct_keys(_keys)
          @fields
        end
      end

      module TupleMethods
        def deconstruct
          @fields.values
        end

        def to_a
          deconstruct
        end
      end
    end

    private_constant :ErrorVariant
  end
end
