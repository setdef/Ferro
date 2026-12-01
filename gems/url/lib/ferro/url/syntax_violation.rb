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
    # SPDX-SnippetComment: SyntaxViolation, its variants, and their
    #   descriptions from url 2.5.9 src/parser.rs:106-156
    #++

    class SyntaxViolation
      private_class_method :new

      def initialize(name, description = Native.syntax_violation_description(name), debug = Native.syntax_violation_debug(name), to_i = Native.syntax_violation_to_i(name)) # :nodoc:
        @name = name
        @description = -description
        @debug = -debug
        @to_i = to_i
        freeze
      end

      def self.reported(name, description, to_i)
        return const_get(name, false) if const_defined?(name, false)

        new(name.to_sym, description, name, to_i)
      end
      private_class_method :reported

      def ==(other)
        other.is_a?(SyntaxViolation) && other.debug == @debug
      end

      def dup
        self
      end

      def clone(freeze: true)
        raise ArgumentError, "can't unfreeze #{self.class}" if freeze == false

        self
      end

      attr_reader :description

      def to_s
        @description
      end

      def debug
        @debug
      end

      def to_i
        @to_i
      end

      Backslash = new(:Backslash)

      C0SpaceIgnored = new(:C0SpaceIgnored)

      EmbeddedCredentials = new(:EmbeddedCredentials)

      ExpectedDoubleSlash = new(:ExpectedDoubleSlash)

      ExpectedFileDoubleSlash = new(:ExpectedFileDoubleSlash)

      FileWithHostAndWindowsDrive = new(:FileWithHostAndWindowsDrive)

      NonUrlCodePoint = new(:NonUrlCodePoint)

      NullInFragment = new(:NullInFragment)

      PercentDecode = new(:PercentDecode)

      TabOrNewlineIgnored = new(:TabOrNewlineIgnored)

      UnencodedAtSign = new(:UnencodedAtSign)
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
