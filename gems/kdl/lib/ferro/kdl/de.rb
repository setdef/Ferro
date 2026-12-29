# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0
#++

module Ferro
  module Kdl
    module De
      def self.from_str(*arguments)
        case arguments
        in [text] then read_any(text)
        in [type, text] then read_typed(type, text)
        else raise ArgumentError, "wrong number of arguments (given #{arguments.size}, expected 1..2)"
        end
      end

      def self.read_any(text)
        result = Native.de_from_str(text)
        return result if result.is_a?(::Hash)

        raise Error.__send__(:described, result)
      end

      def self.read_typed(type, text)
        return read_any(text) if type == :any

        nodes, classes = Model.compile(type, reading: true)
        read, result = Native.de_from_str_typed(nodes, classes, text)
        return _ = result if read

        raise Error.__send__(:described, result)
      end
      private_class_method :read_any, :read_typed

      class Error < StandardError
        attr_reader :span, :diagnostic

        def self.from(kdl_error)
          error = Arguments.typed(KdlError, kdl_error)
          fields = error.diagnostics.map { |diagnostic| Arguments.diagnostic_fields(diagnostic) }
          described(Native.de_error_from(error.input, fields))
        end

        def self.missing_field(field)
          described(Native.de_error_missing_field(field))
        end

        def self.duplicate_field(field)
          described(Native.de_error_duplicate_field(field))
        end

        def self.unknown_field(field, expected)
          described(Native.de_error_unknown_field(field, expected))
        end

        def self.unknown_variant(variant, expected)
          described(Native.de_error_unknown_variant(variant, expected))
        end

        def self.invalid_length(len, exp)
          described(Native.de_error_invalid_length(Arguments.typed(::Integer, len), exp))
        end

        def self.invalid_type(unexp, exp)
          name, held = Arguments.unexpected(unexp)
          described(Native.de_error_invalid_type(name, held, exp))
        end

        def self.invalid_value(unexp, exp)
          name, held = Arguments.unexpected(unexp)
          described(Native.de_error_invalid_value(name, held, exp))
        end

        def self.described(description)
          message, span, diagnostic, debug, answers, native = description
          new(message).tap do |error|
            error.instance_variable_set(:@span, span && Snapshot.span(span))
            error.instance_variable_set(:@diagnostic, diagnostic && Arguments.diagnostic(-diagnostic[0], diagnostic[1]))
            error.instance_variable_set(:@debug, debug)
            error.instance_variable_set(:@diagnosis, Diagnosis.read(answers))
            error.instance_variable_set(:@native, native)
          end
        end
        private_class_method :described

        def debug
          @debug || Native.de_error_custom(message)[3]
        end

        def description
          warn("#{self.class}#description is deprecated: use the Display impl or to_string()", uplevel: 1, category: :deprecated)
          std_answers.first
        end

        def source
          std_answers[1]
        end

        def code
          diagnosis.code
        end

        def severity
          diagnosis.severity
        end

        def help
          diagnosis.help
        end

        def url
          diagnosis.url
        end

        def source_code
          diagnosis.source_code
        end

        def labels
          diagnosis.labels
        end

        def related
          diagnosis.related
        end

        def diagnostic_source
          diagnosis.diagnostic_source
        end

        private attr_reader :native # :nodoc:

        private def std_answers
          Native.de_error_std(message)
        end

        private def diagnosis
          @diagnosis || Diagnosis.read(Native.de_error_custom(message)[4])
        end
      end
    end
  end
end
