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
    # === Examples
    #
    #   violations = []
    #   url = Ferro::Url::Url.options
    #     .syntax_violation_callback(->(violation) { violations << violation })
    #     .parse("https:////example.com")
    #   url.as_str # => "https://example.com/"
    #   violations.map(&:debug) # => ["ExpectedDoubleSlash"]
    #
    # Each constant's example calls this +forgiven+, which answers the URL
    # the parser made of +input+ and the names of the violations it
    # reported, in order:
    #
    #   def forgiven(input)
    #     found = []
    #     url = Ferro::Url::Url.options
    #       .syntax_violation_callback(->(violation) { found << violation.debug })
    #       .parse(input)
    #     [url.as_str, found]
    #   end
    #
    #   forgiven("https://example.com/") # => ["https://example.com/", []]
    class SyntaxViolation
      private_class_method :new

      # Creates the variant named +name+. The constants are the only
      # instances.
      #
      # [name] Symbol, the crate's name for the variant.
      def initialize(name)
        @name = name
        @description = Native.syntax_violation_description(name).freeze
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

      # "backslash": a <tt>\\</tt> where a special URL, such as an +http+
      # one, has a <tt>/</tt>. The parser reads it as a slash.
      #
      #   forgiven("https://example.com\\a") # => ["https://example.com/a", ["Backslash"]]
      Backslash = new(:Backslash)

      # "leading or trailing control or space character are ignored in
      # URLs": the input starts or ends with a space or a control
      # character. The parser drops them.
      #
      #   forgiven(" https://example.com/ ") # => ["https://example.com/", ["C0SpaceIgnored"]]
      C0SpaceIgnored = new(:C0SpaceIgnored)

      # "embedding authentication information (username or password) in an
      # URL is not recommended": the URL has a username or a password. The
      # parser keeps them.
      #
      #   forgiven("https://user:pass@example.com/") # => ["https://user:pass@example.com/", ["EmbeddedCredentials"]]
      EmbeddedCredentials = new(:EmbeddedCredentials)

      # "expected //": a special URL's scheme is not followed by exactly
      # <tt>//</tt>, as in <tt>https:example.com</tt> or
      # <tt>https:////example.com</tt>. The parser reads the host as if
      # the two slashes were there.
      #
      #   forgiven("https:example.com") # => ["https://example.com/", ["ExpectedDoubleSlash"]]
      ExpectedDoubleSlash = new(:ExpectedDoubleSlash)

      # "expected // after file:": a +file+ URL's scheme is not followed by
      # <tt>//</tt>. The parser reads it as a URL with an empty host.
      #
      #   forgiven("file:/tmp/a") # => ["file:///tmp/a", ["ExpectedFileDoubleSlash"]]
      ExpectedFileDoubleSlash = new(:ExpectedFileDoubleSlash)

      # "file: with host and Windows drive letter": a +file+ URL has both a
      # host and a path that starts with a drive letter such as
      # <tt>C:</tt>. The URL Standard drops the host here; the crate
      # reports the violation and keeps it.
      #
      #   forgiven("file://example.com/C:/a") # => ["file://example.com/C:/a", ["FileWithHostAndWindowsDrive"]]
      FileWithHostAndWindowsDrive = new(:FileWithHostAndWindowsDrive)

      # "non-URL code point": the path, query, or fragment holds a
      # character the URL Standard does not allow there, such as a space,
      # <tt>^</tt>, or <tt>{</tt>, reported once for each. The parser
      # percent-encodes it. A letter outside ASCII, such as <tt>é</tt>, is
      # allowed, and is encoded without a report.
      #
      #   forgiven("https://example.com/a b") # => ["https://example.com/a%20b", ["NonUrlCodePoint"]]
      NonUrlCodePoint = new(:NonUrlCodePoint)

      # "NULL characters are ignored in URL fragment identifiers": the
      # fragment holds a NUL character. Whatever the text says, the parser
      # keeps it, percent-encoded as <tt>%00</tt>.
      #
      #   forgiven("https://example.com/#a\u0000b") # => ["https://example.com/#a%00b", ["NullInFragment"]]
      NullInFragment = new(:NullInFragment)

      # "expected 2 hex digits after %": a <tt>%</tt> is not followed by
      # two hexadecimal digits. The parser keeps the text as it is.
      #
      #   forgiven("https://example.com/%zz") # => ["https://example.com/%zz", ["PercentDecode"]]
      PercentDecode = new(:PercentDecode)

      # "tabs or newlines are ignored in URLs": the input holds a tab, a
      # line feed, or a carriage return between its first and last
      # characters. The parser drops each one. One at the start or the end
      # is reported as C0SpaceIgnored.
      #
      #   forgiven("https://exa\tmple.com/") # => ["https://example.com/", ["TabOrNewlineIgnored"]]
      TabOrNewlineIgnored = new(:TabOrNewlineIgnored)

      # "unencoded @ sign in username or password": the part before the
      # host holds more than one <tt>@</tt>. The parser takes the last one
      # as the end of the credentials and percent-encodes the others, and
      # reports EmbeddedCredentials too.
      #
      #   forgiven("https://us@er@example.com/") # => ["https://us%40er@example.com/", ["EmbeddedCredentials", "UnencodedAtSign"]]
      UnencodedAtSign = new(:UnencodedAtSign)
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
