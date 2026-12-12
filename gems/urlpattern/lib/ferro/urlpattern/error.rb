# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require "ferro/url"
require_relative "internal/tuple_variant"

module Ferro
  module Urlpattern
    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: MIT
    # SPDX-SnippetCopyrightText: 2018-2021 the Deno authors
    # SPDX-SnippetComment: Error, its variants, and their Display text from
    #   urlpattern 0.6.0 src/error.rs:1-76
    #++

    class Error < StandardError
      def self.from_native(variant, payload)
        fields = case payload
        in [Symbol => parse_error] if variant == "Url" then [::Ferro::Url::ParseError.const_get(parse_error, false).new]
        else payload
        end
        const_get(variant, false).new(*fields)
      end

      def description
        warn("#{self.class}#description is deprecated: use the Display impl or to_string()", uplevel: 1, category: :deprecated)
        std_answers.first
      end

      def source
        std_answers[1]
      end

      private def std_answers
        Native.error_std
      end

      class BaseUrlRequired < Error
        def initialize(message = "a relative input without a base URL is not valid")
          super
        end

        def debug
          "BaseUrlRequired"
        end
      end

      class BaseUrlWithInit < Error
        def initialize(message = "specifying both an init object, and a separate base URL is not valid")
          super
        end

        def debug
          "BaseUrlWithInit"
        end
      end

      class Tokenizer < Error
        include TupleVariant

        private def check(fields)
          raise ArgumentError, "wrong number of arguments (given #{fields.size}, expected 2)" unless fields.size == 2

          error, position = fields
          raise TypeError, "wrong argument type #{position.class} (expected Integer)" unless position.is_a?(Integer)

          case error
          in :IncompleteEscapeCode | :InvalidName | { InvalidRegex: String, **nil } then [error.dup.freeze, position]
          else raise TypeError, "wrong argument #{error.inspect} (expected a TokenizerError)"
          end
        end

        def debug
          error, position = deconstruct
          reason = case error
          in { InvalidRegex: String => text } then "InvalidRegex(#{Native.debug_string(text)})"
          else error.to_s
          end
          "Tokenizer(#{reason}, #{position})"
        end

        private def crate_message(fields)
          error, position = fields
          reason = case error
          in { InvalidRegex: String => text } then "invalid regex: #{text}"
          in :IncompleteEscapeCode then "incomplete escape code"
          in :InvalidName then "invalid name; must be at least length 1"
          end
          "tokenizer error: #{reason} (at char #{position})"
        end
      end

      class Parser < Error
        include TupleVariant

        private def check(fields)
          raise ArgumentError, "wrong number of arguments (given #{fields.size}, expected 1)" unless fields.size == 1

          case fields.first
          in { DuplicateName: String, **nil } | { ExpectedToken: [Symbol, Symbol, String], **nil } => error then [error.dup.freeze]
          else raise TypeError, "wrong argument #{fields.first.inspect} (expected a ParserError)"
          end
        end

        def debug
          inner = case deconstruct.first
          in { DuplicateName: name } then "DuplicateName(#{Native.debug_string(name)})"
          in { ExpectedToken: [expected, found, value] } then "ExpectedToken(#{expected}, #{found}, #{Native.debug_string(value)})"
          end
          "Parser(#{inner})"
        end

        private def crate_message(fields)
          case fields.first
          in { DuplicateName: name }
            "parser error: pattern contains duplicate name #{name}"
          in { ExpectedToken: [expected, found, value] }
            "parser error: expected token #{expected}, found '#{value}' of type #{found}"
          end
        end
      end

      class Url < Error
        include TupleVariant

        private def check(fields)
          raise ArgumentError, "wrong number of arguments (given #{fields.size}, expected 1)" unless fields.size == 1

          parse_error = fields.first
          unless parse_error.is_a?(::Ferro::Url::ParseError)
            raise TypeError, "wrong argument type #{parse_error.class} (expected Ferro::Url::ParseError)"
          end

          [parse_error]
        end

        def debug
          inner = deconstruct.first.debug
          "Url(#{inner})" if inner
        end

        private def crate_message(fields)
          fields.first.message
        end
      end

      class RegExp < Error
        include TupleVariant

        private def check(fields)
          raise ArgumentError, "wrong number of arguments (given #{fields.size}, expected 1)" unless fields.size == 1
          raise TypeError, "wrong argument type #{fields.first.class} (expected nil)" unless fields.first.nil?

          [nil]
        end

        def debug
          "RegExp(())"
        end

        private def crate_message(_fields)
          "regexp error"
        end
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
