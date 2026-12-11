# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require_relative "internal/error_variant"

module Ferro
  module UsageLib
    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: MIT
    # SPDX-SnippetCopyrightText: 2025 Jeff Dickey
    # SPDX-SnippetComment: the miette module of usage-lib 7.6.0,
    #   src/miette.rs:1-176
    #++

    module Miette
      class Error < StandardError
        def self.new(error)
          raise TypeError, "wrong argument type #{error.class} (expected Exception)" unless error.is_a?(Exception)

          message, debug = Error.__send__(:texts_of, error)
          made = allocate
          made.__send__(:hold, error, debug)
          Exception.instance_method(:initialize).bind_call(made, message)
          made
        end

        def self.msg(message)
          new(MietteError.new(message))
        end

        def self.from(error)
          raise TypeError, "wrong argument type #{error.class} (expected Ferro::UsageLib::Error::UsageErr)" unless
            error.is_a?(UsageLib::Error::UsageErr)

          new(error)
        end

        def downcast_ref(klass)
          raise TypeError, "wrong argument type #{klass.class} (expected Module)" unless klass.is_a?(Module)

          @inner if klass === @inner
        end

        def debug
          @debug or raise TypeError, "#{@inner.class} has no Rust value for these fields"
        end

        def description
          warn("#{self.class}#description is deprecated: use the Display impl or to_string()", uplevel: 1, category: :deprecated)
          std_answers.first
        end

        def source
          held = std_answers[1]
          return @inner&.cause if held&.first == :chained

          ErrorVariant.held(held)
        end

        private def std_answers
          inner = @inner
          return Native.miette_chain_std(Error.__send__(:messages_of, inner)) unless inner && inner.class.is_a?(ErrorVariant)

          path = Arguments.path_of((_ = inner.class).__send__(:variant_class))
          Native.miette_std(path, inner.__send__(:native_fields)) || inner.__send__(:std_answers)
        end

        private_class_method def self.texts_of(error)
          if error.class.is_a?(ErrorVariant)
            texts = Native.miette_texts(Arguments.path_of((_ = error.class).__send__(:variant_class)), error.__send__(:native_fields))
            return texts || [error.message, nil]
          end

          Native.miette_chain_texts(Error.__send__(:messages_of, error))
        end

        private_class_method def self.messages_of(error)
          messages = [] #: Array[String]
          seen = {} #: Hash[Exception, bool]
          seen.compare_by_identity
          cause = error #: Exception?
          while cause && !seen.key?(cause)
            seen[cause] = true
            messages << Arguments.string(cause.message)
            cause = cause.cause
          end
          messages
        end

        private_class_method def self.from_native(message, debug, fields)
          error = allocate
          inner = _ = fields.first
          error.__send__(:hold, inner && Arguments.failure(inner.drop(1)), debug)
          Exception.instance_method(:initialize).bind_call(error, message)
          error
        end

        private def hold(inner, debug)
          @inner = inner
          @debug = debug.freeze
        end
      end

      Report = Error

      class MietteError < StandardError
        extend ErrorVariant
        include ErrorVariant::Methods

        tuple_fields :text

        def initialize(text)
          build({ field0: text })
        end
        undef_method :deconstruct, :to_a
      end

      def self.miette(message)
        Error.msg(message)
      end

      def self.bail(message)
        raise miette(message)
      end

      class SourceSpan
        def initialize(offset, len)
          raise TypeError, "wrong argument type #{offset.class} (expected Ferro::UsageLib::Miette::SourceOffset)" unless
            offset.is_a?(SourceOffset)

          @offset = offset.__send__(:value)
          @len = Arguments.usize(len)

          freeze
        end

        def self.from(value)
          case value
          when Range
            first = Arguments.usize(value.begin)
            last = Arguments.usize(value.end) - (value.exclude_end? ? 0 : -1)
            new(SourceOffset.from(first), [last - first, 0].max)
          else
            offset, len = Array(value)
            new(SourceOffset.from(_ = offset), _ = len)
          end
        end

        def self.default
          from([0, 0])
        end

        private_class_method def self.from_native(field)
          parts = _ = field
          from([parts[1], parts[2]])
        end

        def offset
          @offset
        end

        def len
          @len
        end

        def is_empty
          @len.zero?
        end

        def ==(other)
          other.is_a?(SourceSpan) && other.offset == offset && other.len == len
        end

        def dup
          self
        end

        def clone(freeze: nil)
          raise ArgumentError, "can't unfreeze #{self.class}" if freeze == false

          self
        end

        def debug
          Native.span_debug(@offset, @len)
        end
      end

      class SourceOffset
        private_class_method :new

        def self.from(value)
          new(Arguments.usize(value))
        end

        def self.default
          from(0)
        end

        def initialize(value) # :nodoc:
          @value = value
          freeze
        end

        def ==(other)
          other.is_a?(SourceOffset) && other.__send__(:value) == @value
        end

        def dup
          self
        end

        def clone(freeze: nil)
          raise ArgumentError, "can't unfreeze #{self.class}" if freeze == false

          self
        end

        def debug
          Native.offset_debug(@value)
        end

        private def value
          @value
        end
      end

      class NamedSource
        def initialize(name, source)
          @name = Arguments.frozen_string(name.to_s)
          @inner = Arguments.frozen_string(source)
          freeze
        end

        def name
          @name
        end

        def inner
          @inner
        end

        def ==(other)
          other.is_a?(NamedSource) && other.name == name && other.inner == inner
        end

        def debug
          Native.named_source_debug(@name, @inner)
        end

        def read_span(span, context_lines_before, context_lines_after)
          span = Arguments.span(span)
          before = Arguments.usize(context_lines_before)
          after = Arguments.usize(context_lines_after)
          tag, *answer = Native.named_source_read_span(@name, @inner, span, before, after)
          if tag == :error
            kind, code, text = _ = answer
            raise Arguments.read_span_error(kind, code, text)
          end

          data, offset, len, name, line, column, line_count, language = _ = answer
          {
            data: Arguments.freeze_string(data),
            span: offset...(offset + len),
            name: name && Arguments.freeze_string(name),
            line:,
            column:,
            line_count:,
            language: language && Arguments.freeze_string(language),
          }
        end
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
