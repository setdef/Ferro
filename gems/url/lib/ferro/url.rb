# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require_relative "url/version"
require "ferro/url/ferro_url"
require_relative "url/arguments"
require_relative "url/error"
require_relative "url/parse_error"
require_relative "url/syntax_violation"
require_relative "url/position"
require_relative "url/host"
require_relative "url/opaque_origin"
require_relative "url/origin"
require_relative "url/parse_options"
require_relative "url/url"
require_relative "url/path_segments_mut"
require_relative "url/url_query"
require_relative "url/form_urlencoded"

# The namespace of ferro-url.
#
# ferro-url defines one module here, Ferro::Url, which parses URLs as
# browsers do. Start there. Other gems of the Ferro project
# (https://github.com/setdef/Ferro), each binding one Rust library to
# Ruby, add modules beside it.
module Ferro
  #--
  # SPDX-SnippetBegin
  # SPDX-License-Identifier: MIT OR Apache-2.0
  # SPDX-SnippetCopyrightText: 2013-2025 The rust-url developers
  # SPDX-SnippetComment: the crate overview from url 2.5.9 src/lib.rs:9-128
  #++

  # Parses, resolves, and serializes URLs by the WHATWG URL Standard, the
  # rules browsers follow.
  #
  # Ruby's +URI+ follows RFC 3986, an older and stricter grammar, so the
  # two disagree about many strings a browser accepts: backslashes,
  # missing slashes, international domains, ports. A Ruby program that
  # must read a link the way a browser will gets a different answer from
  # +URI+, or an exception where the browser goes on.
  #
  # This module binds the url crate one to one. Parse with Url.parse,
  # which raises a ParseError when the text is not a URL; read and change
  # components with Url's methods; resolve references against a base with
  # Url#join, as a browser resolves <tt>href="../main.css"</tt>; and
  # encode forms with FormUrlencoded.
  #
  # == The url crate
  #
  # In this documentation, "the url crate", or "the crate" once an entry
  # has named it, means the Rust library this gem binds: url 2.5.9, with
  # \form_urlencoded 1.2.3, which the url crate re-exports as
  # <tt>url::form_urlencoded</tt> and this gem binds as FormUrlencoded.
  # +Url+ means the class Ferro::Url::Url, and "a URL" means any URL. A
  # Rust crate is a library, as a gem is.
  #
  # - The url crate's documentation: https://docs.rs/url/2.5.9/url/
  # - Its source: https://docs.rs/crate/url/2.5.9/source/
  # - \form_urlencoded's documentation:
  #   https://docs.rs/form_urlencoded/1.2.3/form_urlencoded/
  # - Its source: https://docs.rs/crate/form_urlencoded/1.2.3/source/
  #
  # The crate parses international domain names with idna 1.1.0 and
  # percent-encodes with percent-encoding 2.3.2; this release of the gem
  # builds with exactly those versions. An entry that mirrors an item of
  # the crate links to that item's file and lines at the version above,
  # such as {src/lib.rs:318-342}[https://docs.rs/crate/url/2.5.9/source/src/lib.rs#318-342]
  # for Url.parse, and then says what a Ruby caller sees that a Rust
  # caller would not.
  #
  # == Exceptions
  #
  # Every exception a call into this gem raises is a StandardError of one
  # of the classes below. Each method's entry also lists the classes it
  # raises, and links here.
  #
  # [ParseError]
  #   The text is not a URL, or not a host: Url.parse and its siblings,
  #   Url#join, Url#set_host, ParseOptions#parse, and Host.parse. It is
  #   raised as one of its subclasses, one for each reason the crate gives,
  #   such as ParseError::EmptyHost, with the crate's message, such as
  #   <tt>empty host</tt>. <tt>rescue Ferro::Url::ParseError</tt> covers
  #   every reason.
  # [Error]
  #   The crate refused the call and gave no reason: a part the URL cannot
  #   have (Url#set_port on a <tt>mailto:</tt> URL), a file path that is
  #   not absolute, the path segments of a cannot-be-a-base URL. The
  #   message says which of the crate's functions refused, as in
  #   <tt>url::Url::set_port returned Err(())</tt>. A panic inside the
  #   crate that the gem does not refuse first raises it too, with the
  #   message <tt>url panicked: ...</tt>. <tt>rescue Ferro::Url::Error</tt>
  #   covers both.
  # [TypeError]
  #   An argument of a class the method does not take: +nil+, a Symbol, or
  #   an Integer where text goes (<tt>no implicit conversion of nil into
  #   String</tt>), +nil+, a String, or an Integer where an Enumerable
  #   goes, as for the pairs of Url.parse_with_params and
  #   FormUrlencoded::Serializer#extend_pairs, the names of
  #   FormUrlencoded::Serializer#extend_keys_only, or the segments of
  #   PathSegmentsMut#extend (<tt>wrong argument type NilClass for iter
  #   (expected an Enumerable)</tt>), a String where an IPAddr or a Url goes, a Range of
  #   anything but Position values, an inclusive Range, a callback that
  #   does not answer +call+, or an encoding override that returns no
  #   String. Also +dup+ or +clone+ of a FormUrlencoded::ByteSerialize,
  #   which cannot be copied, and sending one to another Ractor on Ruby
  #   4.0 (Ruby 4.1 raises Ractor::Error).
  # [EncodingError]
  #   A String the gem cannot read as UTF-8 text: one in UTF-8 that holds
  #   invalid bytes (<tt>invalid byte sequence in UTF-8</tt>), or a binary
  #   String with a byte over 127 (<tt>expected utf-8, got ASCII-8BIT</tt>).
  #   A String in another encoding, such as ISO-8859-1 or UTF-16, is
  #   converted to UTF-8 first. FormUrlencoded.parse and
  #   FormUrlencoded.byte_serialize read any String's bytes and never raise
  #   it.
  # [RangeError]
  #   A number outside what the crate takes: a port outside 0 to 65535 for
  #   Url#set_port (<tt>fixnum too big to convert into `u16`</tt>), a
  #   start position for FormUrlencoded::Serializer.for_suffix below 0 or
  #   past what the system can address, or a slice of a Url whose start
  #   falls after its end (<tt>byte range starts at 25 but ends at 12</tt>).
  # [ArgumentError]
  #   An input the crate would panic on, refused first with Rust's
  #   message: FormUrlencoded::Serializer#clear from a start inside a
  #   character, or PathSegmentsMut#debug on a URL with a query or a
  #   fragment. Also <tt>clone(freeze: false)</tt> on a Position,
  #   SyntaxViolation, or ParseOptions, which cannot be unfrozen.
  # [IOError]
  #   An object that is used up: a Url after Url#into_string, a
  #   PathSegmentsMut or FormUrlencoded::Serializer after the block it was
  #   given to, or a Serializer after FormUrlencoded::Serializer#finish.
  #   Also Url#socket_addrs, when the lookup fails: a URL with no host
  #   (<tt>No host name in the URL</tt>) or no port, or a name the
  #   system's resolver cannot find, with the system's message, such as
  #   <tt>failed to lookup address information: Name or service not
  #   known</tt>.
  # [SystemCallError]
  #   Url#socket_addrs on Unix, when the system's resolver fails with an
  #   OS error (+EAI_SYSTEM+): the +Errno+ class of that error.
  # [FrozenError]
  #   A method that changes a Url, called on a frozen one: every +set_+
  #   method, Url#query_pairs_mut, and Url#path_segments_mut. Also a
  #   FormUrlencoded::Serializer that writes to a frozen String, such as a
  #   <tt>""</tt> literal in a file with
  #   <tt># frozen_string_literal: true</tt>.
  #
  # An exception that your block or callable raises, in
  # Url#socket_addrs, ParseOptions#encoding_override,
  # ParseOptions#syntax_violation_callback, or
  # FormUrlencoded::Serializer#encoding_override, reaches you unchanged.
  #
  # === Rescuing the right class
  #
  # Rescue the classes your input can cause. A link from a web page can
  # fail to parse, and its bytes can fail to be UTF-8:
  #
  #   def link_target(text)
  #     Ferro::Url::Url.parse(text).to_s
  #   rescue Ferro::Url::ParseError, EncodingError
  #     nil
  #   end
  #
  #   link_target("https://example.com/docs") # => "https://example.com/docs"
  #   link_target("http://[:::1]") # => nil
  #   link_target("https://example.com/\xff") # => nil
  #
  # Error and ParseError are separate classes, so a rescue of one misses
  # the other:
  #
  #   # Wrong: Ferro::Url::Error does not cover ParseError.
  #   begin
  #     Ferro::Url::Url.parse("http://[:::1]")
  #   rescue Ferro::Url::Error
  #     nil
  #   end
  #   # raises Ferro::Url::ParseError::InvalidIpv6Address: invalid IPv6 address
  #
  # === Examples
  #
  #   require "ferro/url"
  #
  #   issues = Ferro::Url::Url.parse("https://github.com/rust-lang/rust/issues?labels=E-easy&state=open")
  #   issues.host_str # => "github.com"
  #   issues.query_pairs.to_a # => [["labels", "E-easy"], ["state", "open"]]
  #
  #   Ferro::Url::Url.parse("http://[:::1]")
  #   # raises Ferro::Url::ParseError::InvalidIpv6Address: invalid IPv6 address
  #
  #   page = Ferro::Url::Url.parse("http://servo.github.io/rust-url/url/index.html")
  #   page.join("../main.css").as_str # => "http://servo.github.io/rust-url/main.css"
  module Url
    private_constant :Native, :Arguments
  end

  #--
  # SPDX-SnippetEnd
  #++
end
