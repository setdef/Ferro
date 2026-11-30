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
    # SPDX-SnippetComment: ParseOptions, its methods, and their docs from
    #   url 2.5.9 src/lib.rs:251-315 and :607-632
    #++

    # Full configuration for the URL parser.
    #
    # Url.parse takes a string and nothing else. Parsing a link against
    # the page it came from, encoding a form's query in a legacy encoding,
    # or collecting the mistakes the parser forgave each needs one more
    # setting.
    #
    # Start from Url.options, chain the settings you need, and call #parse.
    # A ParseOptions is frozen: each setter returns a new one and leaves
    # the receiver as it was, so one set of options can serve many parses.
    # The type in {the url crate}[rdoc-ref:Ferro::Url@The+url+crate] is +Copy+, which in
    # Rust means a value copied bit for bit wherever it is passed, so a
    # copy cannot be told from its original.
    #
    # Mirrors the crate's +ParseOptions+ ({src/lib.rs:251-315}[https://docs.rs/crate/url/2.5.9/source/src/lib.rs#251-315]).
    #
    # === Examples
    #
    #   api = Ferro::Url::Url.parse("https://api.example.com")
    #   options = Ferro::Url::Url.options.base_url(api)
    #   options.parse("version.json").as_str # => "https://api.example.com/version.json"
    #
    #   violations = []
    #   Ferro::Url::Url.options
    #     .syntax_violation_callback(->(violation) { violations << violation })
    #     .parse("https:////example.com")
    #   violations # => [Ferro::Url::SyntaxViolation::ExpectedDoubleSlash]
    class ParseOptions
      private_class_method :new

      # The options with no base URL, no encoding override, and no syntax
      # violation callback, as Url.options returns them.
      #
      # [base_url] Url or +nil+.
      # [encoding_override] Callable or +nil+.
      # [violation_fn] Callable or +nil+.
      def initialize(base_url, encoding_override, violation_fn)
        @base_url = base_url
        @encoding_override = encoding_override
        @violation_fn = violation_fn
        freeze
      end

      # Returns the receiver. Every ParseOptions is frozen, so a copy could
      # not differ from it, as with an Integer. The crate derives +Copy+ and
      # +Clone+ (Rust's copy on request, as +dup+ is Ruby's) for
      # +ParseOptions+
      # ({src/lib.rs:252}[https://docs.rs/crate/url/2.5.9/source/src/lib.rs#252]),
      # so a Rust copy cannot be told from its original either.
      #
      # === Example
      #
      #   options = Ferro::Url::Url.options
      #   options.dup.equal?(options) # => true
      def dup
        self
      end

      # Returns the receiver, as #dup does. <tt>clone(freeze: false)</tt>
      # raises +ArgumentError+, as it does for an Integer, since a
      # ParseOptions cannot be unfrozen.
      #
      # [freeze] +true+, +false+, or +nil+, as Object#clone takes it.
      #
      # === Example
      #
      #   Ferro::Url::Url.options.clone(freeze: false)
      #   # raises ArgumentError, "can't unfreeze Ferro::Url::ParseOptions"
      def clone(freeze: true)
        raise ArgumentError, "can't unfreeze #{self.class}" if freeze == false

        self
      end

      # Returns options that parse relative references against +new+. See
      # the notes of Url#join for more details about how this base is
      # considered when parsing. Without a base, #parse raises
      # ParseError::RelativeUrlWithoutBase for a relative reference; with a
      # cannot-be-a-base base, such as a <tt>data:</tt> URL, it raises
      # ParseError::RelativeUrlWithCannotBeABaseBase.
      #
      # The options keep +new+ itself, not a copy, and #parse reads it as it
      # is then: a change to that Url between parses changes what later
      # parses resolve against. To keep the base fixed, pass a frozen copy,
      # <tt>url.dup.freeze</tt>. A Rust caller's options borrow the base,
      # so no Rust code can change it while they exist.
      #
      # Anything but a Url or +nil+ raises TypeError
      # ({Exceptions}[rdoc-ref:Ferro::Url@Exceptions]). Mirrors the crate's
      # <tt>ParseOptions::base_url</tt>
      # ({src/lib.rs:261-268}[https://docs.rs/crate/url/2.5.9/source/src/lib.rs#261-268]).
      #
      # [new] Url, or +nil+ for none.
      #
      # === Examples
      #
      #   page = Ferro::Url::Url.parse("https://example.net/docs/intro.html")
      #   links = Ferro::Url::Url.options.base_url(page.dup.freeze)
      #   links.parse("setup.html").as_str # => "https://example.net/docs/setup.html"
      #   links.parse("/about").as_str # => "https://example.net/about"
      #
      #   # Wrong: the options keep the Url, so changing it moves later parses.
      #   base = Ferro::Url::Url.parse("https://a.example/")
      #   options = Ferro::Url::Url.options.base_url(base)
      #   base.set_host("b.example")
      #   options.parse("x").as_str # => "https://b.example/x"
      def base_url(new)
        raise TypeError, "wrong argument type #{new.class} (expected #{Url})" unless new.nil? || new.is_a?(Url)

        self.class.__send__(:new, new, @encoding_override, @violation_fn)
      end

      # Returns options that encode query strings with +new+. This is a
      # legacy concept only relevant for HTML: a page served in
      # ISO-8859-1 submits its forms' queries in ISO-8859-1.
      #
      # +new+ is any object that responds to +call+: the parser calls it
      # once with each query string as UTF-8 text and percent-encodes the
      # bytes of the String it returns. The path and the fragment stay
      # UTF-8, and so does the query of a URL whose scheme is not special,
      # such as <tt>foo:</tt>. It runs inside the parse; after an exception from it, the parser
      # encodes the rest of the URL as UTF-8 without calling it again, and
      # #parse raises the exception once the parser returns. A return value
      # that is not a String raises TypeError then.
      #
      # Anything but +nil+ or an object that answers +call+ raises
      # TypeError here ({Exceptions}[rdoc-ref:Ferro::Url@Exceptions]).
      # Mirrors the crate's <tt>ParseOptions::encoding_override</tt>
      # ({src/lib.rs:270-275}[https://docs.rs/crate/url/2.5.9/source/src/lib.rs#270-275]).
      #
      # [new] Callable from a String to a String, or +nil+ for UTF-8.
      #
      # === Examples
      #
      #   latin1 = ->(text) { text.encode("ISO-8859-1").b }
      #   options = Ferro::Url::Url.options.encoding_override(latin1)
      #   options.parse("http://example.com/é?q=é").as_str # => "http://example.com/%C3%A9?q=%E9"
      #   options.parse("foo://example.com/?q=é").query # => "q=%C3%A9"
      #
      #   # A character the encoding lacks raises from inside the parse:
      #   options.parse("http://example.com/?q=€")
      #   # raises Encoding::UndefinedConversionError, "U+20AC from UTF-8 to ISO-8859-1"
      def encoding_override(new)
        self.class.__send__(:new, @base_url, callable(new), @violation_fn)
      end

      # Returns options that call +new+ for each non-fatal SyntaxViolation
      # that occurs during parsing, with the violation. The parse still
      # succeeds, and the URL is the one the parser made of the input.
      #
      # It runs inside the parse, as #encoding_override's callable does, and
      # #parse raises an exception it raises. Anything but +nil+ or an
      # object that answers +call+ raises TypeError here
      # ({Exceptions}[rdoc-ref:Ferro::Url@Exceptions]). A
      # Ruby callable may push to an Array it closes over, as the example
      # does. The crate takes an +Fn+, a Rust closure that may not change
      # what it captures, so a Rust caller collects violations through a
      # +RefCell+, a cell whose contents can change behind a shared
      # reference. Mirrors the crate's
      # <tt>ParseOptions::syntax_violation_callback</tt>
      # ({src/lib.rs:277-302}[https://docs.rs/crate/url/2.5.9/source/src/lib.rs#277-302]).
      #
      # [new] Callable taking a SyntaxViolation, or +nil+ for none.
      #
      # === Example
      #
      #   violations = []
      #   url = Ferro::Url::Url.options
      #     .syntax_violation_callback(->(violation) { violations << violation })
      #     .parse("https:////example.com")
      #   url.as_str # => "https://example.com/"
      #   violations # => [Ferro::Url::SyntaxViolation::ExpectedDoubleSlash]
      def syntax_violation_callback(new)
        self.class.__send__(:new, @base_url, @encoding_override, callable(new))
      end

      # Parses a URL string with the configuration so far, as Url.parse
      # does with none. The base URL is copied first, so a callback that
      # changes it cannot change the parse under way.
      #
      # A string that does not parse raises a ParseError subclass, such as
      # ParseError::RelativeUrlWithoutBase for <tt>../a</tt> without a
      # base. An exception from a callback reaches you unchanged. Wrong
      # arguments raise as the +input+ line says
      # ({Exceptions}[rdoc-ref:Ferro::Url@Exceptions]). The parse takes time
      # in proportion to the input's length, with Ruby's global VM lock
      # held, so other threads wait until it returns. Mirrors the crate's
      # <tt>ParseOptions::parse</tt>
      # ({src/lib.rs:304-314}[https://docs.rs/crate/url/2.5.9/source/src/lib.rs#304-314]).
      #
      # [input] String, read as UTF-8 text. A String in another encoding is
      #         converted to UTF-8 first, and an object that answers
      #         +to_str+ is converted to a String. Invalid bytes, or a
      #         binary String with a byte over 127, raise EncodingError;
      #         +nil+ and other objects raise TypeError.
      #
      # === Examples
      #
      #   Ferro::Url::Url.options.parse("https://example.net").as_str # => "https://example.net/"
      #   Ferro::Url::Url.options.parse("../a") # raises Ferro::Url::ParseError::RelativeUrlWithoutBase
      def parse(input)
        base = @base_url
        Arguments.url(Native.url_options_parse(input, base && Arguments.native(base), encoder, reporter))
      end

      # +new+, a callable or +nil+; anything else raises +TypeError+.
      private def callable(new)
        raise TypeError, "#{new.class} does not respond to call" unless new.nil? || new.respond_to?(:call)

        new
      end

      # The callable the native layer calls for the encoding override:
      # text in, the bytes of the user's String out.
      private def encoder
        encoding = @encoding_override
        return unless encoding

        -> (text) { Arguments.encoded(encoding.method(:call).call(text)) }
      end

      # The callable the native layer calls for a violation, by variant
      # name.
      private def reporter
        report = @violation_fn
        return unless report

        -> (name) { report.method(:call).call(SyntaxViolation.const_get(name, false)) }
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
