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
    # SPDX-SnippetComment: ParseError, its variants, and their Display text
    #   from url 2.5.9 src/parser.rs:49-98
    #++

    # Errors that can occur during parsing.
    #
    # A URL fails to parse for a handful of reasons, each with a different
    # remedy: a relative reference needs a base, a port must be a number
    # under 65536, a host cannot be empty. One error for all of them would
    # leave you guessing which.
    #
    # Each variant of +ParseError+ in
    # {the url crate}[rdoc-ref:Ferro::Url@The+url+crate] is a subclass,
    # whose message is the crate's text for it and whose +debug+ is its
    # name. Rescue ParseError for any of them, or one subclass for one
    # cause; {Exceptions}[rdoc-ref:Ferro::Url@Exceptions] lists the
    # methods that raise it. The crate marks the enum +non_exhaustive+, so
    # a later release of it may add variants; one this gem does not know
    # raises ParseError itself, with the crate's message.
    #
    # Mirrors the crate's +ParseError+ ({src/parser.rs:49-98}[https://docs.rs/crate/url/2.5.9/source/src/parser.rs#49-98]).
    #
    # === Example
    #
    #   def stylesheet(href)
    #     Ferro::Url::Url.parse(href)
    #   rescue Ferro::Url::ParseError::RelativeUrlWithoutBase
    #     Ferro::Url::Url.parse("https://example.com/css/").join(href)
    #   end
    #
    #   stylesheet("main.css").as_str # => "https://example.com/css/main.css"
    #   stylesheet("http://[:::1]") # raises Ferro::Url::ParseError::InvalidIpv6Address
    class ParseError < StandardError
      # The crate's message for each variant, by class name.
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

      # Whether +other+ is an error of the same variant, whatever the two
      # messages and backtraces. Ruby's Exception#== compares those too, so
      # two errors raised in different places would differ; this compares
      # as the crate's equality (+PartialEq+ and +Eq+, derived on
      # +ParseError+ at {src/parser.rs:55}[https://docs.rs/crate/url/2.5.9/source/src/parser.rs#55])
      # does, by variant alone, since no variant has a field. The crate
      # derives no hashing (+Hash+), so +eql?+ and +hash+ stay Ruby's.
      #
      # [other] Object.
      #
      # === Example
      #
      #   Ferro::Url::ParseError::EmptyHost.new ==
      #     Ferro::Url::ParseError::EmptyHost.new("another message") # => true
      def ==(other)
        other.instance_of?(self.class)
      end

      # Creates the error. Without a +message+, or with +nil+, a variant's
      # message is the crate's.
      #
      # [message] String, the error message.
      #
      # === Example
      #
      #   Ferro::Url::ParseError::EmptyHost.new.message # => "empty host"
      def initialize(message = nil)
        super(message || MESSAGES[self.class.name.to_s.split("::").last.to_s.to_sym])
      end

      # The scheme needs a host, and the input gives an empty one, as in
      # <tt>http://</tt>. Host.parse of an empty String raises it too.
      #
      # === Example
      #
      #   Ferro::Url::Url.parse("http://")
      #   # raises Ferro::Url::ParseError::EmptyHost, "empty host"
      class EmptyHost < ParseError
        # The variant's name, <tt>EmptyHost</tt>, as the crate's +Debug+ text has
        # it: what Rust's <tt>{:?}</tt> formatting prints, formatted by Rust.
        # +inspect+ stays Ruby's. Mirrors the crate's
        # <tt>#[derive(Debug)]</tt> on +ParseError+ ({src/parser.rs:55}[https://docs.rs/crate/url/2.5.9/source/src/parser.rs#55]).
        #
        # === Example
        #
        #   Ferro::Url::ParseError::EmptyHost.new.debug # => "EmptyHost"
        def debug
          Native.parse_error_debug(:EmptyHost)
        end
      end

      # The domain fails IDNA processing (UTS #46), which every domain of a
      # special URL, such as an +http+ one, goes through. A space in the
      # domain fails it, and so does a label that starts with
      # <tt>xn--</tt>, the mark of Punycode, when what follows does not
      # decode to a label a domain may hold: <tt>xn--a</tt> decodes to
      # U+0080, a control character. In a URL whose scheme is not special,
      # a space raises InvalidDomainCharacter instead.
      #
      # === Examples
      #
      #   Ferro::Url::Url.parse("http://xn--a/")
      #   # raises Ferro::Url::ParseError::IdnaError, "invalid international domain name"
      #   Ferro::Url::Url.parse("http://exa mple/") # raises Ferro::Url::ParseError::IdnaError
      class IdnaError < ParseError
        # The variant's name, <tt>IdnaError</tt>, as the crate's +Debug+ text has
        # it: what Rust's <tt>{:?}</tt> formatting prints, formatted by Rust.
        # +inspect+ stays Ruby's. Mirrors the crate's
        # <tt>#[derive(Debug)]</tt> on +ParseError+ ({src/parser.rs:55}[https://docs.rs/crate/url/2.5.9/source/src/parser.rs#55]).
        #
        # === Example
        #
        #   Ferro::Url::ParseError::IdnaError.new.debug # => "IdnaError"
        def debug
          Native.parse_error_debug(:IdnaError)
        end
      end

      # The port is not a number from 0 to 65535, or holds anything but
      # digits, as in <tt>:99999</tt>, <tt>:-1</tt>, or <tt>:8080:1</tt>.
      #
      # === Example
      #
      #   Ferro::Url::Url.parse("http://example.com:99999/")
      #   # raises Ferro::Url::ParseError::InvalidPort, "invalid port number"
      class InvalidPort < ParseError
        # The variant's name, <tt>InvalidPort</tt>, as the crate's +Debug+ text has
        # it: what Rust's <tt>{:?}</tt> formatting prints, formatted by Rust.
        # +inspect+ stays Ruby's. Mirrors the crate's
        # <tt>#[derive(Debug)]</tt> on +ParseError+ ({src/parser.rs:55}[https://docs.rs/crate/url/2.5.9/source/src/parser.rs#55]).
        #
        # === Example
        #
        #   Ferro::Url::ParseError::InvalidPort.new.debug # => "InvalidPort"
        def debug
          Native.parse_error_debug(:InvalidPort)
        end
      end

      # A host whose last label is a number is read as an IPv4 address,
      # and this one is not a valid address: five parts, or a part over
      # 255.
      #
      # === Example
      #
      #   Ferro::Url::Url.parse("http://1.2.3.4.5/")
      #   # raises Ferro::Url::ParseError::InvalidIpv4Address, "invalid IPv4 address"
      #   Ferro::Url::Url.parse("http://256.0.0.1/") # raises Ferro::Url::ParseError::InvalidIpv4Address
      class InvalidIpv4Address < ParseError
        # The variant's name, <tt>InvalidIpv4Address</tt>, as the crate's +Debug+ text has
        # it: what Rust's <tt>{:?}</tt> formatting prints, formatted by Rust.
        # +inspect+ stays Ruby's. Mirrors the crate's
        # <tt>#[derive(Debug)]</tt> on +ParseError+ ({src/parser.rs:55}[https://docs.rs/crate/url/2.5.9/source/src/parser.rs#55]).
        #
        # === Example
        #
        #   Ferro::Url::ParseError::InvalidIpv4Address.new.debug # => "InvalidIpv4Address"
        def debug
          Native.parse_error_debug(:InvalidIpv4Address)
        end
      end

      # A host in <tt>[]</tt> brackets is not a valid IPv6 address.
      #
      # === Example
      #
      #   Ferro::Url::Url.parse("http://[:::1]")
      #   # raises Ferro::Url::ParseError::InvalidIpv6Address, "invalid IPv6 address"
      class InvalidIpv6Address < ParseError
        # The variant's name, <tt>InvalidIpv6Address</tt>, as the crate's +Debug+ text has
        # it: what Rust's <tt>{:?}</tt> formatting prints, formatted by Rust.
        # +inspect+ stays Ruby's. Mirrors the crate's
        # <tt>#[derive(Debug)]</tt> on +ParseError+ ({src/parser.rs:55}[https://docs.rs/crate/url/2.5.9/source/src/parser.rs#55]).
        #
        # === Example
        #
        #   Ferro::Url::ParseError::InvalidIpv6Address.new.debug # => "InvalidIpv6Address"
        def debug
          Native.parse_error_debug(:InvalidIpv6Address)
        end
      end

      # The host of a URL whose scheme is not special, or a host given to
      # Host.parse_opaque, holds a character no host may, such as a
      # space. In a special URL the same space raises IdnaError.
      #
      # === Example
      #
      #   Ferro::Url::Url.parse("foo://exa mple/")
      #   # raises Ferro::Url::ParseError::InvalidDomainCharacter, "invalid domain character"
      class InvalidDomainCharacter < ParseError
        # The variant's name, <tt>InvalidDomainCharacter</tt>, as the crate's +Debug+ text has
        # it: what Rust's <tt>{:?}</tt> formatting prints, formatted by Rust.
        # +inspect+ stays Ruby's. Mirrors the crate's
        # <tt>#[derive(Debug)]</tt> on +ParseError+ ({src/parser.rs:55}[https://docs.rs/crate/url/2.5.9/source/src/parser.rs#55]).
        #
        # === Example
        #
        #   Ferro::Url::ParseError::InvalidDomainCharacter.new.debug # => "InvalidDomainCharacter"
        def debug
          Native.parse_error_debug(:InvalidDomainCharacter)
        end
      end

      # The input has no scheme, so it is a relative reference, and there
      # is no base URL to resolve it against. An empty String raises it
      # too. Parse it with Url#join, or with ParseOptions#base_url set.
      #
      # === Example
      #
      #   Ferro::Url::Url.parse("../main.css")
      #   # raises Ferro::Url::ParseError::RelativeUrlWithoutBase, "relative URL without a base"
      #   Ferro::Url::Url.parse("https://example.com/css/site.css").join("../main.css").as_str
      #   # => "https://example.com/main.css"
      class RelativeUrlWithoutBase < ParseError
        # The variant's name, <tt>RelativeUrlWithoutBase</tt>, as the crate's +Debug+ text has
        # it: what Rust's <tt>{:?}</tt> formatting prints, formatted by Rust.
        # +inspect+ stays Ruby's. Mirrors the crate's
        # <tt>#[derive(Debug)]</tt> on +ParseError+ ({src/parser.rs:55}[https://docs.rs/crate/url/2.5.9/source/src/parser.rs#55]).
        #
        # === Example
        #
        #   Ferro::Url::ParseError::RelativeUrlWithoutBase.new.debug # => "RelativeUrlWithoutBase"
        def debug
          Native.parse_error_debug(:RelativeUrlWithoutBase)
        end
      end

      # The base URL has no hierarchy to resolve a relative path or query
      # against: its path is opaque text, not segments, as in a
      # <tt>data:</tt> or <tt>mailto:</tt> URL (a cannot-be-a-base URL).
      # A reference that is only a fragment still works.
      #
      # === Examples
      #
      #   Ferro::Url::Url.parse("data:text/plain,Stuff").join("other")
      #   # raises Ferro::Url::ParseError::RelativeUrlWithCannotBeABaseBase, "relative URL with a cannot-be-a-base base"
      #   Ferro::Url::Url.parse("data:text/plain,Stuff").join("#top").as_str # => "data:text/plain,Stuff#top"
      class RelativeUrlWithCannotBeABaseBase < ParseError
        # The variant's name, <tt>RelativeUrlWithCannotBeABaseBase</tt>, as the crate's +Debug+ text has
        # it: what Rust's <tt>{:?}</tt> formatting prints, formatted by Rust.
        # +inspect+ stays Ruby's. Mirrors the crate's
        # <tt>#[derive(Debug)]</tt> on +ParseError+ ({src/parser.rs:55}[https://docs.rs/crate/url/2.5.9/source/src/parser.rs#55]).
        #
        # === Example
        #
        #   Ferro::Url::ParseError::RelativeUrlWithCannotBeABaseBase.new.debug # => "RelativeUrlWithCannotBeABaseBase"
        def debug
          Native.parse_error_debug(:RelativeUrlWithCannotBeABaseBase)
        end
      end

      # Url#set_host on a cannot-be-a-base URL, such as a
      # <tt>mailto:</tt> one, which has no host to set, with any argument,
      # +nil+ included.
      #
      # === Example
      #
      #   Ferro::Url::Url.parse("mailto:rms@example.net").set_host("example.com")
      #   # raises Ferro::Url::ParseError::SetHostOnCannotBeABaseUrl, "a cannot-be-a-base URL doesn’t have a host to set"
      class SetHostOnCannotBeABaseUrl < ParseError
        # The variant's name, <tt>SetHostOnCannotBeABaseUrl</tt>, as the crate's +Debug+ text has
        # it: what Rust's <tt>{:?}</tt> formatting prints, formatted by Rust.
        # +inspect+ stays Ruby's. Mirrors the crate's
        # <tt>#[derive(Debug)]</tt> on +ParseError+ ({src/parser.rs:55}[https://docs.rs/crate/url/2.5.9/source/src/parser.rs#55]).
        #
        # === Example
        #
        #   Ferro::Url::ParseError::SetHostOnCannotBeABaseUrl.new.debug # => "SetHostOnCannotBeABaseUrl"
        def debug
          Native.parse_error_debug(:SetHostOnCannotBeABaseUrl)
        end
      end

      # The URL would be longer than 4 GB, which the crate does not
      # support. Reaching it takes an input or a change of over 4 GB, so
      # the example shows only the message.
      #
      # === Example
      #
      #   Ferro::Url::ParseError::Overflow.new.message # => "URLs more than 4 GB are not supported"
      class Overflow < ParseError
        # The variant's name, <tt>Overflow</tt>, as the crate's +Debug+ text has
        # it: what Rust's <tt>{:?}</tt> formatting prints, formatted by Rust.
        # +inspect+ stays Ruby's. Mirrors the crate's
        # <tt>#[derive(Debug)]</tt> on +ParseError+ ({src/parser.rs:55}[https://docs.rs/crate/url/2.5.9/source/src/parser.rs#55]).
        #
        # === Example
        #
        #   Ferro::Url::ParseError::Overflow.new.debug # => "Overflow"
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
