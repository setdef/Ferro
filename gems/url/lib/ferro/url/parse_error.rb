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

      def self.reported(debug, message)
        error = new(message)
        error.instance_variable_set(:@debug, -debug)
        error
      end
      private_class_method :reported

      def ==(other)
        other.instance_of?(self.class)
      end

      def debug
        @debug
      end

      def initialize(message = nil)
        super(message || MESSAGES[self.class.name.to_s.split("::").last.to_s.to_sym])
      end

      class EmptyHost < ParseError
        def debug
          Native.parse_error_debug(:EmptyHost)
        end
      end

      class IdnaError < ParseError
        def debug
          Native.parse_error_debug(:IdnaError)
        end
      end

      class InvalidPort < ParseError
        def debug
          Native.parse_error_debug(:InvalidPort)
        end
      end

      class InvalidIpv4Address < ParseError
        def debug
          Native.parse_error_debug(:InvalidIpv4Address)
        end
      end

      class InvalidIpv6Address < ParseError
        def debug
          Native.parse_error_debug(:InvalidIpv6Address)
        end
      end

      class InvalidDomainCharacter < ParseError
        def debug
          Native.parse_error_debug(:InvalidDomainCharacter)
        end
      end

      class RelativeUrlWithoutBase < ParseError
        def debug
          Native.parse_error_debug(:RelativeUrlWithoutBase)
        end
      end

      class RelativeUrlWithCannotBeABaseBase < ParseError
        def debug
          Native.parse_error_debug(:RelativeUrlWithCannotBeABaseBase)
        end
      end

      class SetHostOnCannotBeABaseUrl < ParseError
        def debug
          Native.parse_error_debug(:SetHostOnCannotBeABaseUrl)
        end
      end

      class Overflow < ParseError
        def debug
          Native.parse_error_debug(:Overflow)
        end
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
