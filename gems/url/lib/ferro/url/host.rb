# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "ipaddr"
require "socket"

module Ferro
  module Url
    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: MIT OR Apache-2.0
    # SPDX-SnippetCopyrightText: 2013-2025 The rust-url developers
    # SPDX-SnippetComment: Host, its variants, their docs, and its methods
    #   from url 2.5.9 src/host.rs:43-212
    #++

    # The host name of an URL.
    #
    # A host is a domain, an IPv4 address, or an IPv6 address, and each
    # follows different rules: a domain goes through IDNA, an address
    # through an address parser and a canonical form. A String would lose
    # which of the three the parser found.
    #
    # Url#host returns one of the three variants, each a frozen value class
    # that includes this module. Hosts compare and hash by value, and sort
    # by variant (Domain, then Ipv4, then Ipv6), then by value, as
    # {the url crate}[rdoc-ref:Ferro::Url@The+url+crate] derives Rust's
    # equality (+Eq+), ordering (+Ord+), and hashing (+Hash+) for them.
    # #to_s writes the host as a URL does, an IPv6 address in brackets.
    #
    # Mirrors the crate's +Host+ ({src/host.rs:43-212}[https://docs.rs/crate/url/2.5.9/source/src/host.rs#43-212]).
    #
    # === Examples
    #
    #   Ferro::Url::Url.parse("https://github.com/rust-lang").host
    #   # => #<data Ferro::Url::Host::Domain domain="github.com">
    #
    #   Ferro::Url::Host.parse("[::1]").to_s # => "[::1]"
    #   Ferro::Url::Host.parse("127.0.0.1").address # => #<IPAddr: IPv4:127.0.0.1/255.255.255.255>
    module Host
      include Comparable

      # Parses a host as the host of an +http+ or other special URL: either
      # an IPv6 address in <tt>[]</tt> square brackets, or a domain, which
      # may turn out to be an IPv4 address. A domain comes back lowercased
      # and in Punycode, and any number the URL Standard reads as an IPv4
      # address, such as <tt>127.1</tt> or <tt>0x7f.1</tt>, comes back as
      # one. A trailing dot stays. Mirrors the crate's <tt>Host::parse</tt>
      # ({src/host.rs:78-83}[https://docs.rs/crate/url/2.5.9/source/src/host.rs#78-83]),
      # the URL Standard's host parser
      # (https://url.spec.whatwg.org/#host-parsing).
      #
      # A host that does not parse raises a ParseError subclass: an empty
      # String raises ParseError::EmptyHost, and an IPv6 address without
      # its brackets raises ParseError::IdnaError, since it is read as a
      # domain. Wrong arguments raise as the +input+ line says
      # ({Exceptions}[rdoc-ref:Ferro::Url@Exceptions]). The parse takes
      # time in proportion to the input's length, with Ruby's global VM
      # lock held, so other threads wait until it returns.
      #
      # [input] String, read as UTF-8 text. A String in another encoding is
      #         converted to UTF-8 first, and an object that answers
      #         +to_str+ is converted to a String. Invalid bytes, or a
      #         binary String with a byte over 127, raise EncodingError;
      #         +nil+ and other objects raise TypeError.
      #
      # === Examples
      #
      #   Ferro::Url::Host.parse("Bücher.example") # => #<data Ferro::Url::Host::Domain domain="xn--bcher-kva.example">
      #   Ferro::Url::Host.parse("127.1").to_s # => "127.0.0.1"
      #   Ferro::Url::Host.parse("[::1]").to_s # => "[::1]"
      #
      #   Ferro::Url::Host.parse("::1") # raises Ferro::Url::ParseError::IdnaError
      #   Ferro::Url::Host.parse("") # raises Ferro::Url::ParseError::EmptyHost
      def self.parse(input)
        Arguments.host(Native.host_parse(input))
      end

      # Parses an opaque host, the host of a URL whose scheme is not
      # special (not +http+, +https+, +ws+, +wss+, +ftp+, or +file+):
      # percent-encoded rather than IDNA-processed, and kept in its case.
      # An address in brackets is still an IPv6 address, and an empty
      # String is an empty Domain. Mirrors the crate's
      # <tt>Host::parse_opaque</tt>
      # ({src/host.rs:85-88}[https://docs.rs/crate/url/2.5.9/source/src/host.rs#85-88]),
      # the URL Standard's opaque host parser
      # (https://url.spec.whatwg.org/#concept-opaque-host-parser).
      #
      # A space or another character no host may hold raises
      # ParseError::InvalidDomainCharacter. Wrong arguments raise as the
      # +input+ line says ({Exceptions}[rdoc-ref:Ferro::Url@Exceptions]).
      # Its cost is that of Host.parse.
      #
      # [input] String, read as UTF-8 text. A String in another encoding is
      #         converted to UTF-8 first, and an object that answers
      #         +to_str+ is converted to a String. Invalid bytes, or a
      #         binary String with a byte over 127, raise EncodingError;
      #         +nil+ and other objects raise TypeError.
      #
      # === Examples
      #
      #   Ferro::Url::Host.parse_opaque("Bücher") # => #<data Ferro::Url::Host::Domain domain="B%C3%BCcher">
      #   Ferro::Url::Host.parse_opaque("") # => #<data Ferro::Url::Host::Domain domain="">
      #   Ferro::Url::Host.parse_opaque("a b") # raises Ferro::Url::ParseError::InvalidDomainCharacter
      def self.parse_opaque(input)
        Arguments.host(Native.host_parse_opaque(input))
      end

      # The host as a URL writes it: a domain as is, an IPv4 address as
      # four decimal numbers, an IPv6 address between <tt>[</tt> and
      # <tt>]</tt> in RFC 5952 form. Mirrors the crate's +Display+ (what
      # Rust's <tt>{}</tt> formatting prints) for +Host+
      # ({src/host.rs:186-198}[https://docs.rs/crate/url/2.5.9/source/src/host.rs#186-198]).
      #
      # === Example
      #
      #   Ferro::Url::Host.parse("[0:0:0:0:0:0:0:1]").to_s # => "[::1]"
      def to_s
        Native.host_to_s(Arguments.host_parts(self))
      end

      # Orders hosts as the crate's +Ord+ does: Domain before Ipv4 before
      # Ipv6, then by value. +nil+ for anything but a Host.
      #
      # [other] Object.
      #
      # === Example
      #
      #   Ferro::Url::Host.parse("example.com") < Ferro::Url::Host.parse("1.2.3.4") # => true
      def <=>(other)
        Native.host_cmp(Arguments.host_parts(self), Arguments.host_parts(other)) if other.is_a?(Host)
      end

      # The variant and its value, as the crate's +Debug+ text has them:
      # what Rust's <tt>{:?}</tt> formatting prints, formatted by Rust.
      # +inspect+ stays Ruby's. Mirrors the crate's
      # <tt>#[derive(Debug)]</tt> on +Host+ ({src/host.rs:45}[https://docs.rs/crate/url/2.5.9/source/src/host.rs#45]).
      #
      # === Example
      #
      #   Ferro::Url::Host.parse("example.com").debug # => "Domain(\"example.com\")"
      #   Ferro::Url::Host.parse("[::1]").debug # => "Ipv6(::1)"
      def debug
        Native.host_debug(Arguments.host_parts(self))
      end

      # Returns the receiver: a Ruby host holds a frozen copy of its
      # domain or address, so there is nothing to turn into an owned value.
      # In Rust, +to_owned+ turns a host that borrows its domain from a
      # +Url+ (points into the URL's text instead of copying it) into one
      # that holds a copy. Mirrors the crate's
      # <tt>Host::to_owned</tt> ({src/host.rs:66-75}[https://docs.rs/crate/url/2.5.9/source/src/host.rs#66-75]).
      #
      # === Example
      #
      #   host = Ferro::Url::Host.parse("example.com")
      #   host.to_owned.equal?(host) # => true
      def to_owned
        self
      end

      # A DNS domain name, as <tt>.</tt> dot-separated labels. Non-ASCII
      # labels are encoded in Punycode per IDNA if this is the host of a
      # special URL, or percent encoded for non-special URLs. Hosts for
      # non-special URLs are also called opaque hosts.
      #
      # #domain answers the text a URL writes, already in Punycode for a
      # special URL, so compare it with a domain you have put through
      # Host.parse, not with what a user typed.
      #
      # === Examples
      #
      #   host = Ferro::Url::Url.parse("https://Bücher.example/").host
      #   host.domain # => "xn--bcher-kva.example"
      #   host == Ferro::Url::Host.parse("BÜCHER.example") # => true
      #
      #   case Ferro::Url::Url.parse("https://github.com/rust-lang").host
      #   in Ferro::Url::Host::Domain[domain] then domain
      #   end # => "github.com"
      class Domain < Data.define(:domain)
        include Host

        ##
        # :attr_reader: domain
        # The domain, a String.
      end

      # An IPv4 address. Url#host_str returns the serialization of this
      # address, as four decimal integers separated by <tt>.</tt> dots.
      #
      # #address is an IPAddr from Ruby's +ipaddr+ library, so its methods
      # answer questions about the address, such as whether it is a
      # loopback or private one.
      #
      # === Examples
      #
      #   host = Ferro::Url::Url.parse("http://127.0.0.1:8080/").host
      #   host.address.to_s # => "127.0.0.1"
      #   host.address.loopback? # => true
      #   Ferro::Url::Url.parse("http://10.0.0.7/").host.address.private? # => true
      #
      #   Ferro::Url::Host::Ipv4.new(IPAddr.new("127.0.0.1")).to_s # => "127.0.0.1"
      class Ipv4 < Data.define(:address)
        include Host

        ##
        # :attr_reader: address
        # The address, an IPv4 IPAddr.
      end

      # An IPv6 address. Url#host_str returns the serialization of that
      # address between <tt>[</tt> and <tt>]</tt> brackets, in the format
      # per RFC 5952 (A Recommendation for IPv6 Address Text
      # Representation): lowercase hexadecimal with maximal <tt>::</tt>
      # compression.
      #
      # #address is an IPAddr, whose +to_s+ has no brackets; Host#to_s and
      # Url#host_str have them, as a URL writes the address.
      #
      # === Examples
      #
      #   host = Ferro::Url::Url.parse("http://[::1]:8080/").host
      #   host.address.to_s # => "::1"
      #   host.to_s # => "[::1]"
      #   host.address.loopback? # => true
      #
      #   Ferro::Url::Host::Ipv6.new(IPAddr.new("::1")).to_s # => "[::1]"
      class Ipv6 < Data.define(:address)
        include Host

        ##
        # :attr_reader: address
        # The address, an IPv6 IPAddr.
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
