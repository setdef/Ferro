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
    # SPDX-SnippetComment: Origin, its variants, their docs, and its
    #   methods from url 2.5.9 src/origin.rs:40-113
    #++

    # The origin of an URL.
    #
    # Two URLs with the same origin are considered to originate from the
    # same entity and can therefore trust each other.
    #
    # The origin is determined based on the scheme as follows:
    #
    # - If the scheme is +blob+ and the path component contains a URL with
    #   the scheme +http+, +https+, or +file+, the origin is the origin of
    #   that URL. Otherwise it is an opaque origin.
    # - If the scheme is +ftp+, +http+, +https+, +ws+, or +wss+, then the
    #   origin is a tuple of the scheme, host, and port.
    # - If the scheme is anything else, the origin is opaque, meaning the
    #   URL does not have the same origin as any other URL.
    #
    # For more information see https://url.spec.whatwg.org/#origin.
    #
    # Url#origin returns one of the two variants, each a frozen value
    # class that includes this module. Origins compare and hash by value,
    # as {the url crate}[rdoc-ref:Ferro::Url@The+url+crate] derives Rust's equality
    # (+Eq+) and hashing (+Hash+) for them.
    #
    # Mirrors the crate's +Origin+ ({src/origin.rs:40-113}[https://docs.rs/crate/url/2.5.9/source/src/origin.rs#40-113]).
    #
    # === Examples
    #
    #   url = Ferro::Url::Url.parse("https://example.com:8443/index.html")
    #   url.origin.ascii_serialization # => "https://example.com:8443"
    #
    #   Ferro::Url::Url.parse("file:///tmp/foo").origin.is_tuple # => false
    module Origin
      # Creates a new opaque origin that is only equal to itself. Mirrors
      # the crate's <tt>Origin::new_opaque</tt> ({src/origin.rs:67-71}[https://docs.rs/crate/url/2.5.9/source/src/origin.rs#67-71]).
      #
      # === Example
      #
      #   Ferro::Url::Origin.new_opaque.is_tuple # => false
      def self.new_opaque
        Arguments.origin(Native.origin_new_opaque)
      end

      # Whether this origin is a (scheme, host, port) tuple (as opposed to
      # an opaque origin). Mirrors the crate's <tt>Origin::is_tuple</tt>
      # ({src/origin.rs:73-77}[https://docs.rs/crate/url/2.5.9/source/src/origin.rs#73-77]).
      #
      # === Example
      #
      #   Ferro::Url::Url.parse("http://example.com").origin.is_tuple # => true
      def is_tuple
        is_a?(Tuple)
      end

      # The ASCII serialization of an origin
      # (https://html.spec.whatwg.org/multipage/#ascii-serialisation-of-an-origin):
      # <tt>null</tt> for an opaque origin, and the port only when it is not
      # the scheme's default. Mirrors the crate's
      # <tt>Origin::ascii_serialization</tt> ({src/origin.rs:79-91}[https://docs.rs/crate/url/2.5.9/source/src/origin.rs#79-91]).
      #
      # === Example
      #
      #   Ferro::Url::Url.parse("https://Bücher.example/").origin.ascii_serialization
      #   # => "https://xn--bcher-kva.example"
      def ascii_serialization
        Native.origin_ascii_serialization(Arguments.origin_parts(self))
      end

      # The Unicode serialization of an origin
      # (https://html.spec.whatwg.org/multipage/#unicode-serialisation-of-an-origin):
      # as #ascii_serialization, with the domain turned back into Unicode.
      # Mirrors the crate's <tt>Origin::unicode_serialization</tt>
      # ({src/origin.rs:93-112}[https://docs.rs/crate/url/2.5.9/source/src/origin.rs#93-112]).
      #
      # === Example
      #
      #   Ferro::Url::Url.parse("https://Bücher.example/").origin.unicode_serialization
      #   # => "https://bücher.example"
      def unicode_serialization
        Native.origin_unicode_serialization(Arguments.origin_parts(self))
      end

      # The variant and its values, as the crate's +Debug+ text has them:
      # what Rust's <tt>{:?}</tt> formatting prints, formatted by Rust.
      # +inspect+ stays Ruby's. Mirrors the crate's
      # <tt>#[derive(Debug)]</tt> on +Origin+
      # ({src/origin.rs:57}[https://docs.rs/crate/url/2.5.9/source/src/origin.rs#57]).
      #
      # === Example
      #
      #   Ferro::Url::Url.parse("https://example.com/").origin.debug # => "Tuple(\"https\", Domain(\"example.com\"), 443)"
      def debug
        Native.origin_debug(Arguments.origin_parts(self))
      end

      # An opaque origin: a globally unique identifier, which no other
      # origin equals. Its +value+ is an OpaqueOrigin, and two Opaque
      # origins are equal only when they hold the same one, as an origin
      # and its +dup+ do.
      #
      # Url#origin makes a new one on every call for a URL with an opaque
      # origin, so even one URL's opaque origins differ from each other:
      # keep the one you got to compare against later.
      #
      # === Examples
      #
      #   sandbox = Ferro::Url::Url.parse("data:text/plain,hi").origin
      #   sandbox.is_tuple # => false
      #   sandbox.value.class # => Ferro::Url::OpaqueOrigin
      #   sandbox.ascii_serialization # => "null"
      #   sandbox == sandbox.dup # => true
      #
      #   # Wrong: each call makes a new opaque origin, so this is never true.
      #   url = Ferro::Url::Url.parse("data:text/plain,hi")
      #   url.origin == url.origin # => false
      class Opaque < Data.define(:value)
        include Origin

        ##
        # :attr_reader: value
        # The OpaqueOrigin.
      end

      # A tuple origin: the URL's scheme, host, and port, which are equal
      # for two URLs of the same origin. The +port+ is always an Integer:
      # the scheme's default when the URL has no port, so
      # <tt>https://example.com</tt> and <tt>https://example.com:443</tt>
      # have one origin, while Url#port answers +nil+ for the first.
      #
      # === Examples
      #
      #   url = Ferro::Url::Url.parse("https://example.com/account")
      #   origin = url.origin
      #   [origin.scheme, origin.host.to_s, origin.port] # => ["https", "example.com", 443]
      #   url.port # => nil
      #
      #   # Two URLs may share data when their origins are equal.
      #   origin == Ferro::Url::Url.parse("https://example.com:443/login").origin # => true
      #   origin == Ferro::Url::Url.parse("http://example.com/account").origin # => false
      #
      #   Ferro::Url::Origin::Tuple.new("https", Ferro::Url::Host::Domain.new("example.com"), 8443)
      #     .ascii_serialization # => "https://example.com:8443"
      class Tuple < Data.define(:scheme, :host, :port)
        include Origin

        ##
        # :attr_reader: scheme
        # The scheme, a String.

        ##
        # :attr_reader: host
        # The Host.

        ##
        # :attr_reader: port
        # The port, an Integer: the scheme's default when the URL has
        # none.
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
