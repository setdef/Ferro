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

    # Non-fatal syntax violations that can occur during parsing.
    #
    # The URL Standard forgives a lot: a backslash for a slash, a missing
    # pair of slashes, a stray tab. The parser of
    # {the url crate}[rdoc-ref:Ferro::Url@The+url+crate] fixes each and
    # parses on, so the result never says what it forgave. A linter, or a
    # form that warns its user about a link, needs to know.
    #
    # Pass a callable to ParseOptions#syntax_violation_callback, and the
    # parser calls it with one of these constants for each violation it
    # forgives. The constants are the only instances: each is frozen,
    # compares equal only to itself, and has the crate's #description. The
    # crate marks the enum +non_exhaustive+, so a later release of it may
    # add violations.
    #
    # Mirrors the crate's +SyntaxViolation+ ({src/parser.rs:106-156}[https://docs.rs/crate/url/2.5.9/source/src/parser.rs#106-156]).
    #
    # === Example
    #
    #   violations = []
    #   url = Ferro::Url::Url.options
    #     .syntax_violation_callback(->(violation) { violations << violation })
    #     .parse("https:////example.com")
    #   url.as_str # => "https://example.com/"
    #   violations.map(&:debug) # => ["ExpectedDoubleSlash"]
    class SyntaxViolation
      private_class_method :new

      # Creates the variant named +name+. The constants are the only
      # instances.
      #
      # [name] Symbol, the crate's name for the variant.
      def initialize(name)
        @name = name
        @description = Native.syntax_violation_description(name)
        freeze
      end

      # Returns the receiver. Every SyntaxViolation is frozen, so a copy
      # could not differ from it, as with an Integer. The crate's type is
      # +Copy+: Rust copies such a value bit for bit wherever it is passed,
      # so a copy cannot be told from its original
      # ({src/parser.rs:112}[https://docs.rs/crate/url/2.5.9/source/src/parser.rs#112]).
      #
      # === Example
      #
      #   Ferro::Url::SyntaxViolation::Backslash.dup.equal?(Ferro::Url::SyntaxViolation::Backslash) # => true
      def dup
        self
      end

      # Returns the receiver, as #dup does. <tt>clone(freeze: false)</tt>
      # raises +ArgumentError+, as it does for an Integer, since a
      # SyntaxViolation cannot be unfrozen.
      #
      # [freeze] +true+, +false+, or +nil+, as Object#clone takes it.
      #
      # === Example
      #
      #   Ferro::Url::SyntaxViolation::Backslash.clone(freeze: false)
      #   # raises ArgumentError, "can't unfreeze Ferro::Url::SyntaxViolation"
      def clone(freeze: true)
        raise ArgumentError, "can't unfreeze #{self.class}" if freeze == false

        self
      end

      # What the violation is, in the crate's words. Mirrors
      # <tt>SyntaxViolation::description</tt> ({src/parser.rs:123-131}[https://docs.rs/crate/url/2.5.9/source/src/parser.rs#123-131]).
      #
      # === Example
      #
      #   Ferro::Url::SyntaxViolation::Backslash.description # => "backslash"
      attr_reader :description

      # The same text as #description. The crate's +Display+ (what Rust's
      # <tt>{}</tt> formatting prints, as +to_s+ is for Ruby) prints it
      # ({src/parser.rs:152-156}[https://docs.rs/crate/url/2.5.9/source/src/parser.rs#152-156]).
      #
      # === Example
      #
      #   Ferro::Url::SyntaxViolation::ExpectedDoubleSlash.to_s # => "expected //"
      def to_s
        @description
      end

      # The variant's name, as the crate's +Debug+ text has it: what
      # Rust's <tt>{:?}</tt> formatting prints, formatted by Rust.
      # +inspect+ stays Ruby's. Mirrors the crate's
      # <tt>#[derive(Debug)]</tt> on +SyntaxViolation+
      # ({src/parser.rs:112}[https://docs.rs/crate/url/2.5.9/source/src/parser.rs#112]).
      #
      # === Example
      #
      #   Ferro::Url::SyntaxViolation::Backslash.debug # => "Backslash"
      def debug
        Native.syntax_violation_debug(@name)
      end

      # backslash
      Backslash = new(:Backslash)

      # leading or trailing control or space character are ignored in URLs
      C0SpaceIgnored = new(:C0SpaceIgnored)

      # embedding authentication information (username or password) in an
      # URL is not recommended
      EmbeddedCredentials = new(:EmbeddedCredentials)

      # expected //
      ExpectedDoubleSlash = new(:ExpectedDoubleSlash)

      # expected // after file:
      ExpectedFileDoubleSlash = new(:ExpectedFileDoubleSlash)

      # file: with host and Windows drive letter
      FileWithHostAndWindowsDrive = new(:FileWithHostAndWindowsDrive)

      # non-URL code point
      NonUrlCodePoint = new(:NonUrlCodePoint)

      # NULL characters are ignored in URL fragment identifiers
      NullInFragment = new(:NullInFragment)

      # expected 2 hex digits after %
      PercentDecode = new(:PercentDecode)

      # tabs or newlines are ignored in URLs
      TabOrNewlineIgnored = new(:TabOrNewlineIgnored)

      # unencoded @ sign in username or password
      UnencodedAtSign = new(:UnencodedAtSign)
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
