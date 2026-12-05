# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

module Ferro
  module Url
    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: MIT OR Apache-2.0
    # SPDX-SnippetCopyrightText: 2013-2025 The rust-url developers
    # SPDX-SnippetComment: ParseError, its variants, their Display text, and
    #   the conversion from idna's Errors from url 2.5.9 src/parser.rs:49-104
    #++

    class ParseError < StandardError
      MESSAGES = {
        EmptyHost: "empty host",
        IdnaError: "invalid international domain name",
        InvalidPort: "invalid port number",
        InvalidIpv4Address: "invalid IPv4 address",
        InvalidIpv6Address: "invalid IPv6 address",
        InvalidDomainCharacter: "invalid domain character",
        RelativeUrlWithoutBase: "relative URL without a base",
        RelativeUrlWithCannotBeABaseBase: "relative URL with a cannot-be-a-base base",
        SetHostOnCannotBeABaseUrl: "a cannot-be-a-base URL doesn’t have a host to set",
        Overflow: "URLs more than 4 GB are not supported",
      }.freeze
      private_constant :MESSAGES

      def self.from(errors)
        expected = "Ferro::Idna::Errors"
        unless errors.class.ancestors.any? { |ancestor| ancestor.name == expected }
          raise TypeError, "wrong argument type #{errors.class} (expected #{expected})"
        end

        IdnaError.new
      end

      def self.reported(debug, message, to_i)
        error = new(message)
        error.instance_variable_set(:@debug, -debug)
        error.instance_variable_set(:@to_i, to_i)
        error
      end
      private_class_method :reported

      def ==(other)
        other.instance_of?(self.class) && other.debug == debug
      end

      def debug
        @debug
      end

      def to_i
        @to_i
      end

      def initialize(message = nil)
        super(message || MESSAGES[variant])
      end

      def description
        warn("#{self.class}#description is deprecated: use the Display impl or to_string()", uplevel: 1, category: :deprecated)
        std_answers.first
      end

      def source
        std_answers[1]
      end

      private def variant
        variants = self.class.ancestors.map { |klass| klass.name.to_s.split("::").last.to_s.to_sym }
        variants.find { |name| MESSAGES.key?(name) }
      end

      private def std_answers
        Native.parse_error_std(variant)
      end

      class EmptyHost < ParseError
        def debug
          Native.parse_error_debug(:EmptyHost)
        end

        def to_i
          Native.parse_error_to_i(:EmptyHost)
        end
      end

      class IdnaError < ParseError
        def debug
          Native.parse_error_debug(:IdnaError)
        end

        def to_i
          Native.parse_error_to_i(:IdnaError)
        end
      end

      class InvalidPort < ParseError
        def debug
          Native.parse_error_debug(:InvalidPort)
        end

        def to_i
          Native.parse_error_to_i(:InvalidPort)
        end
      end

      class InvalidIpv4Address < ParseError
        def debug
          Native.parse_error_debug(:InvalidIpv4Address)
        end

        def to_i
          Native.parse_error_to_i(:InvalidIpv4Address)
        end
      end

      class InvalidIpv6Address < ParseError
        def debug
          Native.parse_error_debug(:InvalidIpv6Address)
        end

        def to_i
          Native.parse_error_to_i(:InvalidIpv6Address)
        end
      end

      class InvalidDomainCharacter < ParseError
        def debug
          Native.parse_error_debug(:InvalidDomainCharacter)
        end

        def to_i
          Native.parse_error_to_i(:InvalidDomainCharacter)
        end
      end

      class RelativeUrlWithoutBase < ParseError
        def debug
          Native.parse_error_debug(:RelativeUrlWithoutBase)
        end

        def to_i
          Native.parse_error_to_i(:RelativeUrlWithoutBase)
        end
      end

      class RelativeUrlWithCannotBeABaseBase < ParseError
        def debug
          Native.parse_error_debug(:RelativeUrlWithCannotBeABaseBase)
        end

        def to_i
          Native.parse_error_to_i(:RelativeUrlWithCannotBeABaseBase)
        end
      end

      class SetHostOnCannotBeABaseUrl < ParseError
        def debug
          Native.parse_error_debug(:SetHostOnCannotBeABaseUrl)
        end

        def to_i
          Native.parse_error_to_i(:SetHostOnCannotBeABaseUrl)
        end
      end

      class Overflow < ParseError
        def debug
          Native.parse_error_debug(:Overflow)
        end

        def to_i
          Native.parse_error_to_i(:Overflow)
        end
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
