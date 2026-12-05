# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: Apache-2.0
#++

module Ferro
  module Kdl
    module De
      def self.from_str(text)
        result = Native.de_from_str(text)
        return result if result.is_a?(::Hash)

        raise Error.__send__(:described, result)
      end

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

        def self.described(description)
          message, span, diagnostic, debug = description
          new(message).tap do |error|
            error.instance_variable_set(:@span, span && Snapshot.span(span))
            error.instance_variable_set(:@diagnostic, diagnostic && Arguments.diagnostic(-diagnostic[0], diagnostic[1]))
            error.instance_variable_set(:@debug, debug)
          end
        end
        private_class_method :described

        def debug
          @debug || Native.de_error_custom(message)[3]
        end
      end
    end
  end
end
