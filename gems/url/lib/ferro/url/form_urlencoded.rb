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
    # SPDX-SnippetCopyrightText: 2013-2016 The rust-url developers
    # SPDX-SnippetComment: the form_urlencoded crate's docs and functions
    #   from form_urlencoded 1.2.3 src/lib.rs:9-172
    #++

    # Parser and serializer for the
    # <tt>application/x-www-form-urlencoded</tt> syntax
    # (https://url.spec.whatwg.org/#application/x-www-form-urlencoded), as
    # used by HTML forms.
    #
    # Converts between a string (such as a URL's query string) and a
    # sequence of (name, value) pairs. Ruby's +URI.decode_www_form+ and
    # +URI.encode_www_form+ do the same job, but +decode_www_form+ refuses
    # any byte over 127 and keeps an empty pair for <tt>&&</tt>, where
    # FormUrlencoded.parse decodes the bytes as UTF-8 and skips the empty
    # piece, as the URL Standard says:
    #
    #   URI.decode_www_form("q=é")
    #   # raises ArgumentError, "the input of URI.decode_www_form must be ASCII only string"
    #   Ferro::Url::FormUrlencoded.parse("q=é").to_a # => [["q", "é"]]
    #
    #   URI.decode_www_form("a=1&&b=2") # => [["a", "1"], ["", ""], ["b", "2"]]
    #   Ferro::Url::FormUrlencoded.parse("a=1&&b=2").to_a # => [["a", "1"], ["b", "2"]]
    #
    # This module binds the \form_urlencoded crate, version 1.2.3, which
    # {the url crate}[rdoc-ref:Ferro::Url@The+url+crate] re-exports whole
    # as <tt>url::form_urlencoded</tt>. Its documentation is at
    # https://docs.rs/form_urlencoded/1.2.3. On this page and on the pages
    # of Parse, ByteSerialize, and Serializer, "the crate" means
    # \form_urlencoded.
    #
    # Mirrors \form_urlencoded 1.2.3 ({src/lib.rs}[https://docs.rs/crate/form_urlencoded/1.2.3/source/src/lib.rs]).
    #
    # === Examples
    #
    #   Ferro::Url::FormUrlencoded.parse("%23first=%25try%25").to_a # => [["#first", "%try%"]]
    #
    #   Ferro::Url::FormUrlencoded::Serializer.new(+"")
    #     .append_pair("foo", "bar & baz")
    #     .append_pair("saison", "Été+hiver")
    #     .finish # => "foo=bar+%26+baz&saison=%C3%89t%C3%A9%2Bhiver"
    module FormUrlencoded
      # Converts a byte string in the
      # <tt>application/x-www-form-urlencoded</tt> syntax into a Parse, an
      # iterator of <tt>[name, value]</tt> pairs.
      #
      # The names and values are percent-decoded, with <tt>+</tt> as a
      # space, and bytes that are not UTF-8 become U+FFFD. For instance,
      # <tt>%23first=%25try%25</tt> will be converted to
      # <tt>[["#first", "%try%"]]</tt>. Pieces split on <tt>&</tt> that are
      # empty are skipped, a piece without <tt>=</tt> has an empty value, a
      # bad percent escape such as <tt>%zz</tt> stays as it is, and an
      # empty String gives no pairs. Each name and value is a new, unfrozen
      # UTF-8 String. Mirrors the crate's +parse+
      # ({src/lib.rs:31-41}[https://docs.rs/crate/form_urlencoded/1.2.3/source/src/lib.rs#31-41]).
      #
      # The parser reads the String's bytes, not its characters, so a
      # String in UTF-16 or another encoding that is not ASCII-compatible
      # decodes to the wrong text: convert it to UTF-8 first. This copies
      # the input once, in time and memory in proportion to its length,
      # with Ruby's global VM lock held; the pairs are decoded later, one
      # each time the Parse is asked. Wrong arguments raise as the +input+
      # line says ({Exceptions}[rdoc-ref:Ferro::Url@Exceptions]).
      #
      # [input] String, read as bytes whatever its encoding, or an object
      #         that answers +to_str+. +nil+ and other objects raise
      #         TypeError.
      #
      # === Examples
      #
      #   Ferro::Url::FormUrlencoded.parse("a=1&b=two+words").to_a # => [["a", "1"], ["b", "two words"]]
      #   Ferro::Url::FormUrlencoded.parse("flag&&q=%zz").to_a # => [["flag", ""], ["q", "%zz"]]
      #   Ferro::Url::FormUrlencoded.parse("q=%E9").to_a # => [["q", "�"]]
      #
      #   # Wrong: a UTF-16 String's bytes include NULs, which decode as text.
      #   Ferro::Url::FormUrlencoded.parse("a=1".encode("UTF-16LE")).to_a # => [["a\u0000", "\u00001\u0000"]]
      #   Ferro::Url::FormUrlencoded.parse("a=1".encode("UTF-16LE").encode("UTF-8")).to_a # => [["a", "1"]]
      def self.parse(input)
        Parse.__send__(:new, Native.form_parse(input))
      end

      # The <tt>application/x-www-form-urlencoded</tt> byte serializer
      # (https://url.spec.whatwg.org/#concept-urlencoded-byte-serializer):
      # a ByteSerialize, an iterator of String slices, which join into the
      # encoding. A space becomes <tt>+</tt>; ASCII letters, digits, and
      # <tt>*-._</tt> stay as they are; every other byte becomes a
      # <tt>%</tt> escape. An empty String gives no slices. Mirrors the
      # crate's +byte_serialize+
      # ({src/lib.rs:117-123}[https://docs.rs/crate/form_urlencoded/1.2.3/source/src/lib.rs#117-123]).
      #
      # It encodes the String's bytes as they are, so an ISO-8859-1
      # <tt>"é"</tt> becomes <tt>%E9</tt> and a UTF-8 one <tt>%C3%A9</tt>;
      # FormUrlencoded::Serializer converts its names and values to UTF-8
      # first. This copies the input once, in time and memory in proportion
      # to its length, with Ruby's global VM lock held; the slices are
      # encoded later, one each time the ByteSerialize is asked. Wrong
      # arguments raise as the +input+ line says
      # ({Exceptions}[rdoc-ref:Ferro::Url@Exceptions]).
      #
      # [input] String, read as bytes whatever its encoding, or an object
      #         that answers +to_str+. +nil+ and other objects raise
      #         TypeError.
      #
      # === Examples
      #
      #   Ferro::Url::FormUrlencoded.byte_serialize("bar & baz").to_a.join # => "bar+%26+baz"
      #   Ferro::Url::FormUrlencoded.byte_serialize("é").to_a.join # => "%C3%A9"
      #   Ferro::Url::FormUrlencoded.byte_serialize("é".encode("ISO-8859-1")).to_a.join # => "%E9"
      #   Ferro::Url::FormUrlencoded.byte_serialize("").to_a # => []
      def self.byte_serialize(input)
        ByteSerialize.__send__(:new, Native.form_byte_serialize(input))
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end

require_relative "form_urlencoded/parse"
require_relative "form_urlencoded/byte_serialize"
require_relative "form_urlencoded/serializer"
