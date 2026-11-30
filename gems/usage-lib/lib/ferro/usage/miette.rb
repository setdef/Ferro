# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT
#++

require_relative "error_variant"

module Ferro
  module Usage
    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: MIT
    # SPDX-SnippetCopyrightText: 2025 Jeff Dickey
    # SPDX-SnippetComment: the miette module of usage-lib 7.4.1,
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
          raise TypeError, "wrong argument type #{error.class} (expected Ferro::Usage::Error::UsageErr)" unless
            error.is_a?(Usage::Error::UsageErr)

          new(error)
        end

        def downcast_ref(klass)
          raise TypeError, "wrong argument type #{klass.class} (expected Module)" unless klass.is_a?(Module)

          @inner if klass === @inner
        end

        def debug
          @debug or raise TypeError, "#{@inner.class} has no Rust value for these fields"
        end

        private_class_method def self.texts_of(error)
          if error.class.is_a?(ErrorVariant)
            texts = Native.miette_texts(Arguments.path_of(error.class), error.__send__(:native_fields))
            return texts || [error.message, nil]
          end

          messages = [] #: Array[String]
          seen = {} #: Hash[Exception, bool]
          seen.compare_by_identity
          cause = error #: Exception?
          while cause && !seen.key?(cause)
            seen[cause] = true
            messages << Arguments.string(cause.message)
            cause = cause.cause
          end
          Native.miette_chain_texts(messages)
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
          raise TypeError, "wrong argument type #{offset.class} (expected Ferro::Usage::Miette::SourceOffset)" unless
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
        alias eql? ==

        def hash
          [SourceSpan, @offset, @len].hash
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

        def initialize(value)
          @value = value
          freeze
        end

        def ==(other)
          other.is_a?(SourceOffset) && other.__send__(:value) == @value
        end
        alias eql? ==

        def hash
          [SourceOffset, @value].hash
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
          @name = Arguments.string(name.to_s).freeze
          @inner = Arguments.string(source).freeze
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
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
