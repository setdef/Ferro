# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT
#++

module Ferro
  module Usage
    # What usage's error classes share: the fields of their Rust variant, the
    # crate's texts, and the round trip to the native layer
    # (doc/contributors/design/gems/usage-lib.md, "UsageErr"). Private to the
    # gem.
    #
    # A class extends it and names its fields with ErrorVariant#struct_fields
    # (a Rust struct variant: a reader each, +new+ by keyword) or
    # ErrorVariant#tuple_fields (a tuple variant: +deconstruct+ and +to_a+,
    # +new+ by position). Each field has a kind, which says what Ruby
    # value it holds and how it crosses to Rust:
    #
    # [+:text+] a String: Rust's +String+, or a +PathBuf+'s text.
    # [+:int+] an Integer: Rust's +usize+.
    # [+:names+] an Array of Strings: Rust's <tt>Vec<String></tt>.
    # [+:bytes+] a binary String: a +FromUtf8Error+'s bytes.
    # [+:span+] a Miette::SourceSpan.
    # [+:named+] a Miette::NamedSource.
    # [+:io+] a +SystemCallError+, or an +IOError+: Rust's +io::Error+.
    # [+:miette+] a Miette::MietteError.
    # [+:enum_parse+] an Error::EnumParseError.
    # [+:none+] +nil+: tera's and the hidden +kdl+ module's errors, which
    #   have no Ruby value.
    module ErrorVariant # :nodoc:
      # The kinds of the variant's fields, in Rust's order, by name; the
      # names of a tuple variant's fields are only for this table.
      def field_kinds
        @field_kinds ||= {} #: Hash[Symbol, Symbol]
      end

      # Whether the fields have names, as a Rust struct variant's do.
      def named_fields?
        @named_fields == true
      end

      # Declares a struct variant's fields: a reader each, and +new+ with
      # each as a keyword.
      private def struct_fields(**kinds)
        @named_fields = true
        @field_kinds = kinds.freeze
        kinds.each_key { |name| define_method(name) { (_ = self).instance_variable_get(:@fields).fetch(name) } }
      end

      # Declares a tuple variant's fields, by kind, in Rust's order.
      private def tuple_fields(*kinds)
        include TupleMethods
        @named_fields = false
        @field_kinds = kinds.each_with_index.to_h { |kind, at| [:"field#{at}", kind] }.freeze
      end

      # An error the native layer raised, with usage's texts and the fields
      # it gave, read into Ruby values.
      private def from_native(message, debug, fields)
        error = allocate
        values = field_kinds.each_value.zip(fields).map { |kind, field| ErrorVariant.decode(kind, field) }
        error.__send__(:hold, field_kinds.keys.zip(values).to_h, debug)
        Exception.instance_method(:initialize).bind_call(error, message)
        error
      end

      # The Ruby value of a field the native layer gave.
      def self.decode(kind, field)
        parts = _ = field
        case kind
        when :span then Miette::SourceSpan.__send__(:from_native, parts)
        when :named then Miette::NamedSource.new(parts[1], parts[2])
        when :io then io_error(parts[1], parts[2])
        when :miette, :enum_parse then Arguments.failure(parts.drop(1))
        when :names, :bytes then parts[1]
        else parts
        end
      end

      # The +io::Error+ with OS error code +code+ and text +text+, as Ruby
      # holds one: on Unix, the +SystemCallError+ of its code; otherwise an
      # +IOError+ with Rust's text, which keeps the code for #debug.
      def self.io_error(code, text)
        return (_ = SystemCallError).new(nil, code) if code && !Gem.win_platform?

        IOError.new(text).tap { |error| error.instance_variable_set(:@raw_os_error, code) }
      end

      # +value+, checked to be of +kind+; +TypeError+ otherwise, as Rust's
      # type checker would refuse it.
      def self.check(kind, value)
        value = _ = value
        expected = {
          text: String,
          int: Integer,
          names: Array,
          bytes: String,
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
          return Arguments.string(value).freeze if kind == :text
          return value.b.freeze if kind == :bytes

          return value
        end
        raise TypeError, "wrong argument type #{value.class} (expected #{expected})"
      end

      # The form in which the native layer takes +value+, a field of
      # +kind+.
      def self.encode(kind, value)
        value = _ = value
        case kind
        when :span then [:span, value.offset, value.len]
        when :named then [:named, value.name, value.inner]
        when :io then encode_io(value)
        when :miette, :enum_parse then [:error, Arguments.path_of(value.class), value.__send__(:native_fields)]
        when :names then [kind, value]
        when :bytes then [kind, value.bytes]
        else value
        end
      end

      # An +io::Error+'s code and text, from the Ruby value that holds it.
      def self.encode_io(value)
        if value.is_a?(SystemCallError)
          [:io, value.errno, value.message]
        else
          [:io, value.instance_variable_get(:@raw_os_error), value.message]
        end
      end

      # The instance methods every error class gains.
      module Methods
        # Creates an error of no variant usage has, which no Rust value
        # stands for, so it raises +TypeError+, as for any error built with
        # fields the native layer cannot make a Rust value of.
        def initialize
          build({})
        end

        # Keeps +given+, the fields by name, checked against the class's
        # kinds, and takes usage's message for them.
        private def build(given)
          klass = _ = self.class
          kinds = klass.field_kinds
          fields = kinds.to_h { |name, kind| [name, ErrorVariant.check(kind, given.fetch(name))] }
          native = kinds.map { |name, kind| ErrorVariant.encode(kind, fields.fetch(name)) }
          texts = Native.error_texts(Arguments.path_of(klass), native)
          raise TypeError, "#{klass} has no Rust value for these fields" unless texts

          hold(fields, texts.fetch(1))
          Exception.instance_method(:initialize).bind_call(self, texts.fetch(0))
        end

        # usage's +Debug+ text for this error, formatted by Rust;
        # +inspect+ stays Ruby's.
        def debug
          @debug
        end

        # The fields in the form the native layer takes.
        private def native_fields
          (_ = self.class).field_kinds.map { |name, kind| ErrorVariant.encode(kind, @fields.fetch(name)) }
        end

        # Keeps +fields+ and the +Debug+ text.
        private def hold(fields, debug)
          @fields = fields.freeze
          @debug = debug.freeze
        end
      end

      # The instance methods of a tuple variant's class.
      module TupleMethods
        # The variant's fields, in order, for Ruby's array patterns, as
        # Rust reaches them by position.
        def deconstruct
          @fields.values
        end

        # The variant's fields, in order, as #deconstruct gives them.
        def to_a
          deconstruct
        end
      end
    end

    private_constant :ErrorVariant
  end
end
