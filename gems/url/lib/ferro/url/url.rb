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
    # SPDX-SnippetComment: Url, its methods, their docs, and its trait impls
    #   from url 2.5.9 src/lib.rs:225-2871 and src/slicing.rs:13-39
    #++

    # A parsed URL record, read and changed as a browser reads and changes
    # it.
    #
    # Ruby's +URI+ follows RFC 3986. Browsers follow the WHATWG URL Standard
    # (https://url.spec.whatwg.org/), under which a parser accepts and
    # refuses different strings, normalizes hosts through IDNA, and defines setters that
    # behave as a browser's do. A program that must agree with a browser
    # gets subtly different answers from +URI+.
    #
    # A Url is the record that
    # {the url crate}[rdoc-ref:Ferro::Url@The+url+crate] parses. Read its
    # components with #scheme, #host, #path, and the rest; change them with
    # the +set_+ methods; resolve references against it with #join. URLs
    # compare, order, and hash by their serialization, as the crate's do.
    #
    # Some URLs are said to be cannot-be-a-base: they don't have a
    # username, password, host, or port, and their "path" is an arbitrary
    # string rather than slash-separated segments, as a <tt>data:</tt> URL's
    # is.
    #
    # Mirrors the crate's +Url+
    # ({src/lib.rs:225-2871}[https://docs.rs/crate/url/2.5.9/source/src/lib.rs#225-2871]).
    #
    # == Copies and frozen URLs
    #
    # A Url changes in place: a +set_+ method changes the receiver, and
    # every variable that holds it sees the change. +dup+ and +clone+ give
    # an independent copy, as the crate's +Clone+ (Rust's explicit copy of
    # a value) does. A frozen Url refuses every method that changes it with
    # +FrozenError+, as any frozen Ruby object does.
    # <tt>Ractor.make_shareable</tt> freezes one and lets it cross Ractors;
    # one that is not frozen reaches another Ractor as a copy.
    #
    # #debug answers the crate's +Debug+ text, the form Rust prints for a
    # developer; +inspect+ is Ruby's. A panic in the crate (Rust's crash on
    # a bug), which would end the Ruby process, raises Error instead, and
    # the Url keeps its value from before the call.
    #
    # == Text arguments
    #
    # A method that takes text, such as Url.parse or #set_path, takes a
    # String, or any object with +to_str+, and reads it as UTF-8. A String
    # in another encoding, such as ISO-8859-1, is converted to UTF-8 first,
    # and a binary String passes when its bytes are ASCII. Bytes that are
    # not UTF-8 raise +EncodingError+, and +nil+, a Symbol, or another
    # object without +to_str+ raises +TypeError+
    # ({Exceptions}[rdoc-ref:Ferro::Url@Exceptions]).
    # Every String a Url returns is a new String in UTF-8.
    #
    # The bytes of <tt>é</tt> in ISO-8859-1 parse once they are marked as
    # ISO-8859-1, and fail marked as UTF-8:
    #
    #   latin1 = "https://example.com/caf\xE9".dup.force_encoding("ISO-8859-1")
    #   Ferro::Url::Url.parse(latin1).path # => "/caf%C3%A9"
    #
    #   Ferro::Url::Url.parse("https://example.com/caf\xE9")
    #   # raises EncodingError: invalid byte sequence in UTF-8
    #
    #   Ferro::Url::Url.parse(nil)
    #   # raises TypeError: no implicit conversion of nil into String
    #
    # == Cost
    #
    # Every method but #socket_addrs holds Ruby's global VM lock (the GVL)
    # while the crate works, so no other Ruby thread runs meanwhile. The
    # work grows with the length of the URL: a URL of a few kilobytes
    # parses in microseconds, and one of several megabytes takes
    # milliseconds, all of them with the lock held. Each +set_+ method
    # rewrites the serialization, and each method that returns a String,
    # #as_str included, copies it. +dup+ and +clone+ copy the whole URL.
    #
    # #path_segments and #query_pairs read a copy of the URL taken when you
    # call them. #path_segments splits the whole path at once, so on a path
    # of millions of segments it takes its time before you see the first.
    # #query_pairs decodes one pair each time you ask for one, so +find+ or
    # +first+ stops as soon as it has its answer, where +to_a+ decodes
    # every pair and holds them all in an Array.
    #
    # == Examples
    #
    #   url = Ferro::Url::Url.parse("https://github.com/rust-lang/rust/issues?labels=E-easy&state=open")
    #   url.scheme # => "https"
    #   url.host_str # => "github.com"
    #   url.path_segments.to_a # => ["rust-lang", "rust", "issues"]
    #   url.query # => "labels=E-easy&state=open"
    #   url[Ferro::Url::Position::BeforePath..] # => "/rust-lang/rust/issues?labels=E-easy&state=open"
    #
    #   data_url = Ferro::Url::Url.parse("data:text/plain,Hello?World#")
    #   data_url.cannot_be_a_base # => true
    #   data_url.path # => "text/plain,Hello"
    #
    #   this_document = Ferro::Url::Url.parse("http://servo.github.io/rust-url/url/index.html")
    #   this_document.join("../main.css").as_str # => "http://servo.github.io/rust-url/main.css"
    class Url
      include Comparable

      class << self
        # Parses an absolute URL from a string. It holds Ruby's GVL for a
        # time that grows with the length of +input+
        # ({Cost}[rdoc-ref:Ferro::Url::Url@Cost]).
        #
        # Raises a ParseError variant if +input+ is not an absolute URL,
        # such as ParseError::RelativeUrlWithoutBase for <tt>"/a"</tt> or
        # <tt>""</tt>, and +EncodingError+ or +TypeError+ if it is not
        # UTF-8 text
        # ({Exceptions}[rdoc-ref:Ferro::Url@Exceptions]). Mirrors the crate's <tt>Url::parse</tt>
        # ({src/lib.rs:318-342}[https://docs.rs/crate/url/2.5.9/source/src/lib.rs#318-342]).
        #
        # [input] String, read as UTF-8 text
        #         ({Text arguments}[rdoc-ref:Ferro::Url::Url@Text+arguments]).
        #
        # === Examples
        #
        #   Ferro::Url::Url.parse("https://example.net").as_str # => "https://example.net/"
        #   Ferro::Url::Url.parse("HTTPS://Example.NET:443/a/../b").as_str # => "https://example.net/b"
        #
        #   Ferro::Url::Url.parse("/docs/index.html")
        #   # raises Ferro::Url::ParseError::RelativeUrlWithoutBase: relative URL without a base
        def parse(input)
          Arguments.url(Native.url_parse(input))
        end

        # Parses an absolute URL from a string and adds params to its query
        # string. Existing params are not removed.
        #
        # Raises a ParseError variant if +input+ is not an absolute URL,
        # and +EncodingError+ or +TypeError+ if +input+ or a name or value
        # is not UTF-8 text, or +TypeError+ if +iter+ does not answer +each+
        # (+nil+, a String, or an Integer)
        # ({Exceptions}[rdoc-ref:Ferro::Url@Exceptions]). Mirrors the crate's
        # <tt>Url::parse_with_params</tt> ({src/lib.rs:344-384}[https://docs.rs/crate/url/2.5.9/source/src/lib.rs#344-384]).
        #
        # [input] String, read as UTF-8 text
        #         ({Text arguments}[rdoc-ref:Ferro::Url::Url@Text+arguments]).
        # [iter] Enumerable of name and value pairs, such as an Array of
        #        pairs or a Hash, each name and value a String
        #        ({Text arguments}[rdoc-ref:Ferro::Url::Url@Text+arguments]).
        #
        # === Example
        #
        #   Ferro::Url::Url.parse_with_params("https://example.net?dont=clobberme",
        #     [["lang", "rust"], ["browser", "servo"]]).as_str
        #   # => "https://example.net/?dont=clobberme&lang=rust&browser=servo"
        #
        #   Ferro::Url::Url.parse_with_params("https://example.net/search", { "q" => "rust url", "page" => "2" }).as_str
        #   # => "https://example.net/search?q=rust+url&page=2"
        #
        # No pairs still give the URL an empty query, and a name or value
        # must be a String:
        #
        #   Ferro::Url::Url.parse_with_params("https://example.net/search", []).as_str
        #   # => "https://example.net/search?"
        #   Ferro::Url::Url.parse_with_params("https://example.net/search", { page: 2 })
        #   # raises TypeError: no implicit conversion of Symbol into String
        def parse_with_params(input, iter)
          Arguments.url(Native.url_parse_with_params(input, Arguments.pairs(iter, "iter")))
        end

        # The same as Url.parse, raising the same exceptions
        # ({Exceptions}[rdoc-ref:Ferro::Url@Exceptions]), as the crate's +FromStr+ (what Rust's
        # <tt>"...".parse()</tt> calls) is
        # ({src/lib.rs:2775-2783}[https://docs.rs/crate/url/2.5.9/source/src/lib.rs#2775-2783]).
        #
        # [input] String, read as UTF-8 text
        #         ({Text arguments}[rdoc-ref:Ferro::Url::Url@Text+arguments]).
        #
        # === Example
        #
        #   Ferro::Url::Url.from_str("https://example.net/").host_str # => "example.net"
        def from_str(input)
          parse(input)
        end

        # The same as Url.parse, raising the same exceptions
        # ({Exceptions}[rdoc-ref:Ferro::Url@Exceptions]), as the crate's <tt>TryFrom<&str></tt>
        # (Rust's conversion from a string that can fail) is
        # ({src/lib.rs:2785-2791}[https://docs.rs/crate/url/2.5.9/source/src/lib.rs#2785-2791]).
        #
        # [input] String, read as UTF-8 text
        #         ({Text arguments}[rdoc-ref:Ferro::Url::Url@Text+arguments]).
        #
        # === Example
        #
        #   Ferro::Url::Url.try_from("https://example.net/").scheme # => "https"
        def try_from(input)
          parse(input)
        end

        # Returns a default ParseOptions that can fully configure the URL
        # parser. Mirrors the crate's <tt>Url::options</tt>
        # ({src/lib.rs:606-631}[https://docs.rs/crate/url/2.5.9/source/src/lib.rs#606-631]).
        #
        # === Example
        #
        #   api = Ferro::Url::Url.parse("https://api.example.com")
        #   Ferro::Url::Url.options.base_url(api).parse("version.json").as_str
        #   # => "https://api.example.com/version.json"
        def options
          ParseOptions.__send__(:new, nil, nil, nil)
        end

        # Converts a file name into a URL in the +file+ scheme.
        #
        # Raises Error if the given path is not absolute or, on Windows, if
        # the prefix is not a disk prefix (such as <tt>C:</tt>) or a UNC
        # prefix (<tt>\\\\</tt>), and +TypeError+ if +path+ is neither a
        # String nor an object with +to_path+
        # ({Exceptions}[rdoc-ref:Ferro::Url@Exceptions]). Mirrors the
        # crate's <tt>Url::from_file_path</tt>
        # ({src/lib.rs:2512-2568}[https://docs.rs/crate/url/2.5.9/source/src/lib.rs#2512-2568]).
        #
        # [path] String, or an object with +to_path+, such as a Pathname. A
        #        String's bytes pass to the crate as they are.
        #
        # === Examples
        #
        # On Unix:
        #
        #   Ferro::Url::Url.from_file_path("/tmp/my file.txt").as_str # => "file:///tmp/my%20file.txt"
        #   require "pathname"
        #   Ferro::Url::Url.from_file_path(Pathname("/var/www")).as_str # => "file:///var/www"
        #   Ferro::Url::Url.from_file_path("../foo.txt")
        #   # raises Ferro::Url::Error: url::Url::from_file_path returned Err(())
        #
        # On Windows, where a path starts with a drive or a UNC prefix:
        #
        #   Ferro::Url::Url.from_file_path("C:\\Users\\me\\notes.txt").as_str # => "file:///C:/Users/me/notes.txt"
        #   Ferro::Url::Url.from_file_path("\\\\server\\share\\notes.txt").as_str # => "file://server/share/notes.txt"
        #   Ferro::Url::Url.from_file_path("/tmp/foo.txt")
        #   # raises Ferro::Url::Error: url::Url::from_file_path returned Err(())
        def from_file_path(path)
          Arguments.url(Native.url_from_path(Arguments.path(path), false))
        end

        # Converts a directory name into a URL in the +file+ scheme, with a
        # trailing slash, so that the entire path is considered when using
        # this URL as a base URL.
        #
        # For example, on Unix, <tt>"index.html"</tt> parsed with
        # <tt>Url.from_directory_path("/var/www")</tt> as the base URL is
        # <tt>file:///var/www/index.html</tt>, while with
        # <tt>Url.from_file_path("/var/www")</tt> it is
        # <tt>file:///var/index.html</tt>, which might not be what was
        # intended. Raises Error and +TypeError+ as Url.from_file_path does
        # ({Exceptions}[rdoc-ref:Ferro::Url@Exceptions]). Mirrors the crate's
        # <tt>Url::from_directory_path</tt> ({src/lib.rs:2570-2606}[https://docs.rs/crate/url/2.5.9/source/src/lib.rs#2570-2606]).
        #
        # [path] String, or an object with +to_path+.
        #
        # === Examples
        #
        # On Unix:
        #
        #   Ferro::Url::Url.from_directory_path("/var/www").as_str # => "file:///var/www/"
        #   Ferro::Url::Url.from_directory_path("/var/www").join("index.html").as_str # => "file:///var/www/index.html"
        #   Ferro::Url::Url.from_file_path("/var/www").join("index.html").as_str # => "file:///var/index.html"
        #
        # On Windows:
        #
        #   Ferro::Url::Url.from_directory_path("C:\\inetpub\\wwwroot").as_str # => "file:///C:/inetpub/wwwroot/"
        def from_directory_path(path)
          Arguments.url(Native.url_from_path(Arguments.path(path), true))
        end
      end

      # A Url is made by Url.parse and its siblings, never by Url.new.
      private_class_method :new

      # Parses a string as a URL, with this URL as the base URL.
      #
      # Raises a ParseError variant if +input+ does not parse against this
      # base, such as ParseError::RelativeUrlWithCannotBeABaseBase when
      # this URL is cannot-be-a-base, and +EncodingError+ or +TypeError+ if
      # +input+ is not UTF-8 text
      # ({Exceptions}[rdoc-ref:Ferro::Url@Exceptions]).
      #
      # The inverse of this is #make_relative.
      #
      # Notes:
      #
      # - A trailing slash is significant. Without it, the last path
      #   component is considered to be a "file" name to be removed to get
      #   at the "directory" that is used as the base.
      # - A scheme relative special URL
      #   (https://url.spec.whatwg.org/#scheme-relative-special-url-string)
      #   as input replaces everything in the base URL after the scheme.
      # - An absolute URL (with a scheme) as input replaces the whole base
      #   URL (even the scheme).
      #
      # Mirrors the crate's <tt>Url::join</tt> ({src/lib.rs:412-472}[https://docs.rs/crate/url/2.5.9/source/src/lib.rs#412-472]).
      #
      # [input] String, read as UTF-8 text
      #         ({Text arguments}[rdoc-ref:Ferro::Url::Url@Text+arguments]).
      #
      # === Example
      #
      #   base = Ferro::Url::Url.parse("https://example.net/a/b.html")
      #   base.join("c.png").as_str # => "https://example.net/a/c.png"
      #
      #   base = Ferro::Url::Url.parse("https://example.net/a/b/")
      #   base.join("c.png").as_str # => "https://example.net/a/b/c.png"
      #
      #   base = Ferro::Url::Url.parse("https://alice.com/a")
      #   base.join("//eve.com/b").as_str # => "https://eve.com/b"
      #   base.join("/v1/meta").as_str # => "https://alice.com/v1/meta"
      #   base.join("http://eve.com/b").as_str # => "http://eve.com/b"
      #
      # An empty reference is the base without its fragment:
      #
      #   Ferro::Url::Url.parse("https://example.net/a?b#c").join("").as_str # => "https://example.net/a?b"
      def join(input)
        Arguments.url(Native.url_join(native, input))
      end

      # Creates a relative URL if possible, with this URL as the base URL.
      #
      # This is the inverse of #join. Returns +nil+ if this URL can't be a
      # base for the given URL. This is for example the case if the scheme,
      # host or port are not the same. Raises +TypeError+ if +url+ is not
      # a Url ({Exceptions}[rdoc-ref:Ferro::Url@Exceptions]). Mirrors the crate's
      # <tt>Url::make_relative</tt> ({src/lib.rs:474-604}[https://docs.rs/crate/url/2.5.9/source/src/lib.rs#474-604]).
      #
      # [url] Url.
      #
      # === Example
      #
      #   base = Ferro::Url::Url.parse("https://example.net/a/b.html")
      #   base.make_relative(Ferro::Url::Url.parse("https://example.net/a/c.png")) # => "c.png"
      #
      #   base = Ferro::Url::Url.parse("https://example.net/a/b/")
      #   base.make_relative(Ferro::Url::Url.parse("https://example.net/a/d/c.png")) # => "../d/c.png"
      #
      # The same URL gives <tt>""</tt>, and another host gives +nil+:
      #
      #   base.make_relative(base) # => ""
      #   base.make_relative(Ferro::Url::Url.parse("https://example.org/a/b/")) # => nil
      def make_relative(url)
        Native.url_make_relative(native, Arguments.native(url))
      end

      # Returns the serialization of this URL. Mirrors the crate's
      # <tt>Url::as_str</tt>
      # ({src/lib.rs:633-654}[https://docs.rs/crate/url/2.5.9/source/src/lib.rs#633-654]),
      # which the crate's <tt>AsRef<str></tt>, Rust's way to lend a value
      # as a string,
      # ({src/lib.rs:2865-2871}[https://docs.rs/crate/url/2.5.9/source/src/lib.rs#2865-2871])
      # also returns. A Url has no +to_str+, so Ruby never converts one to a
      # String unasked; call this or #to_s.
      #
      # === Example
      #
      #   Ferro::Url::Url.parse("https://example.net/").as_str # => "https://example.net/"
      def as_str
        Native.url_as_str(native)
      end

      # Returns the serialization of this URL, as the crate's +Display+
      # (Rust's +to_s+) and <tt>From<Url> for String</tt> (its conversion
      # to a String) do
      # ({src/lib.rs:2793-2806}[https://docs.rs/crate/url/2.5.9/source/src/lib.rs#2793-2806]).
      #
      # === Example
      #
      #   Ferro::Url::Url.parse("https://example.net/").to_s # => "https://example.net/"
      def to_s
        as_str
      end

      # Deprecated: use #to_s. Returns the serialization of this URL and
      # uses the Url up.
      #
      # After this call, a Url that is not frozen is used up: any later
      # call on it, or any call that takes it as an argument, raises
      # +IOError+, as a closed IO does. A frozen Url is not used up, since
      # it cannot record that it was without changing after it was frozen.
      # Calling it warns when <tt>Warning[:deprecated]</tt> is on, as Ruby
      # words a deprecated method.
      #
      # The crate deprecated <tt>Url::into_string</tt> in 2.3.0 for
      # <tt>Into<String></tt> (its conversion to a String), which #to_s
      # binds, and keeps it
      # ({src/lib.rs:656-678}[https://docs.rs/crate/url/2.5.9/source/src/lib.rs#656-678]).
      # It takes +self+ by value: Rust moves the URL into the call, and
      # code after it cannot use the URL again.
      #
      # === Example
      #
      #   url = Ferro::Url::Url.parse("https://example.net/")
      #   url.into_string # => "https://example.net/"
      #   url.as_str # raises IOError: Ferro::Url::Url consumed by Url#into_string
      def into_string
        warn "#{self.class}#into_string is deprecated; use #to_s", category: :deprecated, uplevel: 1
        text = as_str
        @consumed = true unless frozen?
        text
      end

      # The crate's +Debug+ text: the URL's components by name, formatted by
      # Rust. +inspect+ stays Ruby's. Mirrors the crate's <tt>Debug for Url</tt>
      # ({src/lib.rs:2808-2825}[https://docs.rs/crate/url/2.5.9/source/src/lib.rs#2808-2825]).
      #
      # === Example
      #
      #   Ferro::Url::Url.parse("https://example.net/").debug
      #   # => "Url { scheme: \"https\", cannot_be_a_base: false, username: \"\", password: None, host: Some(Domain(\"example.net\")), port: None, path: \"/\", query: None, fragment: None }"
      def debug
        Native.url_debug(native)
      end

      # Returns the origin of this URL (https://url.spec.whatwg.org/#origin).
      #
      # Note: this returns an opaque origin for <tt>file:</tt> URLs, which
      # causes <tt>url.origin != url.origin</tt>. Mirrors the crate's
      # <tt>Url::origin</tt> ({src/lib.rs:810-884}[https://docs.rs/crate/url/2.5.9/source/src/lib.rs#810-884]).
      #
      # === Example
      #
      #   Ferro::Url::Url.parse("ftp://example.com/foo").origin
      #   # => #<data Ferro::Url::Origin::Tuple scheme="ftp", host=#<data Ferro::Url::Host::Domain domain="example.com">, port=21>
      #   Ferro::Url::Url.parse("blob:https://example.com/foo").origin.ascii_serialization # => "https://example.com"
      #   Ferro::Url::Url.parse("file:///tmp/foo").origin.is_tuple # => false
      def origin
        Arguments.origin(Native.url_origin(native))
      end

      # Returns the scheme of this URL, lower-cased, as an ASCII string
      # without the <tt>:</tt> delimiter. Mirrors the crate's
      # <tt>Url::scheme</tt> ({src/lib.rs:886-904}[https://docs.rs/crate/url/2.5.9/source/src/lib.rs#886-904]).
      #
      # === Example
      #
      #   Ferro::Url::Url.parse("file:///tmp/foo").scheme # => "file"
      def scheme
        Native.url_str(native, :scheme)
      end

      # Returns whether the URL is special (has a special scheme: +ftp+,
      # +file+, +http+, +https+, +ws+, or +wss+). Mirrors the crate's
      # <tt>Url::is_special</tt> ({src/lib.rs:906-925}[https://docs.rs/crate/url/2.5.9/source/src/lib.rs#906-925]).
      #
      # === Example
      #
      #   Ferro::Url::Url.parse("http:///tmp/foo").is_special # => true
      #   Ferro::Url::Url.parse("moz:///tmp/foo").is_special # => false
      def is_special
        Native.url_bool(native, :is_special)
      end

      # Returns whether the URL has an authority, which can contain a
      # username, password, host, and port number.
      #
      # URLs that do not are either path-only like
      # <tt>unix:/run/foo.socket</tt> or cannot-be-a-base like
      # <tt>data:text/plain,Stuff</tt>. See also #authority. Mirrors the crate's
      # <tt>Url::has_authority</tt> ({src/lib.rs:927-958}[https://docs.rs/crate/url/2.5.9/source/src/lib.rs#927-958]).
      #
      # === Example
      #
      #   Ferro::Url::Url.parse("ftp://rms@example.com").has_authority # => true
      #   Ferro::Url::Url.parse("unix:/run/foo.socket").has_authority # => false
      def has_authority
        Native.url_bool(native, :has_authority)
      end

      # Returns the authority of this URL as an ASCII string.
      #
      # Non-ASCII domains are Punycode-encoded per IDNA if this is the host
      # of a special URL, or percent encoded for non-special URLs. IPv6
      # addresses are given between <tt>[</tt> and <tt>]</tt> brackets.
      # Ports are omitted if they match the well known port of a special
      # URL. Username and password are percent-encoded. See also
      # #has_authority. Mirrors the crate's <tt>Url::authority</tt>
      # ({src/lib.rs:960-999}[https://docs.rs/crate/url/2.5.9/source/src/lib.rs#960-999]).
      #
      # === Example
      #
      #   Ferro::Url::Url.parse("https://user:password@example.com/tmp/foo").authority
      #   # => "user:password@example.com"
      #   Ferro::Url::Url.parse("irc://àlex.рф.example.com:6667/foo").authority
      #   # => "%C3%A0lex.%D1%80%D1%84.example.com:6667"
      #   Ferro::Url::Url.parse("http://àlex.рф.example.com:80/foo").authority
      #   # => "xn--lex-8ka.xn--p1ai.example.com"
      def authority
        Native.url_str(native, :authority)
      end

      # Returns whether this URL is a cannot-be-a-base URL, meaning that
      # parsing a relative URL string with this URL as the base will return
      # an error.
      #
      # This is the case if the scheme and <tt>:</tt> delimiter are not
      # followed by a <tt>/</tt> slash, as is typically the case of
      # <tt>data:</tt> and <tt>mailto:</tt> URLs. Mirrors the crate's
      # <tt>Url::cannot_be_a_base</tt> ({src/lib.rs:1001-1029}[https://docs.rs/crate/url/2.5.9/source/src/lib.rs#1001-1029]).
      #
      # === Example
      #
      #   Ferro::Url::Url.parse("unix:/run/foo.socket").cannot_be_a_base # => false
      #   Ferro::Url::Url.parse("data:text/plain,Stuff").cannot_be_a_base # => true
      def cannot_be_a_base
        Native.url_bool(native, :cannot_be_a_base)
      end

      # Returns the username for this URL (typically the empty string) as a
      # percent-encoded ASCII string. Mirrors the crate's <tt>Url::username</tt>
      # ({src/lib.rs:1031-1060}[https://docs.rs/crate/url/2.5.9/source/src/lib.rs#1031-1060]).
      #
      # === Example
      #
      #   Ferro::Url::Url.parse("ftp://rms@example.com").username # => "rms"
      #   Ferro::Url::Url.parse("ftp://:secret123@example.com").username # => ""
      def username
        Native.url_str(native, :username)
      end

      # Returns the password for this URL, if any, as a percent-encoded
      # ASCII string, or +nil+. Mirrors the crate's <tt>Url::password</tt>
      # ({src/lib.rs:1062-1098}[https://docs.rs/crate/url/2.5.9/source/src/lib.rs#1062-1098]).
      #
      # === Example
      #
      #   Ferro::Url::Url.parse("ftp://rms:secret123@example.com").password # => "secret123"
      #   Ferro::Url::Url.parse("ftp://rms@example.com").password # => nil
      def password
        Native.url_option_str(native, :password)
      end

      # Equivalent to <tt>!url.host.nil?</tt>. Mirrors the crate's
      # <tt>Url::has_host</tt> ({src/lib.rs:1100-1123}[https://docs.rs/crate/url/2.5.9/source/src/lib.rs#1100-1123]).
      #
      # === Example
      #
      #   Ferro::Url::Url.parse("ftp://rms@example.com").has_host # => true
      #   Ferro::Url::Url.parse("data:text/plain,Stuff").has_host # => false
      def has_host
        Native.url_bool(native, :has_host)
      end

      # Returns the string representation of the host (domain or IP
      # address) for this URL, if any, or +nil+.
      #
      # Non-ASCII domains are Punycode-encoded per IDNA if this is the host
      # of a special URL, or percent encoded for non-special URLs. IPv6
      # addresses are given between <tt>[</tt> and <tt>]</tt> brackets.
      # Cannot-be-a-base URLs (typical of <tt>data:</tt> and
      # <tt>mailto:</tt>) and some <tt>file:</tt> URLs don't have a host.
      # See also #host. Mirrors the crate's <tt>Url::host_str</tt>
      # ({src/lib.rs:1125-1167}[https://docs.rs/crate/url/2.5.9/source/src/lib.rs#1125-1167]).
      #
      # === Example
      #
      #   Ferro::Url::Url.parse("https://127.0.0.1/index.html").host_str # => "127.0.0.1"
      #   Ferro::Url::Url.parse("unix:/run/foo.socket").host_str # => nil
      def host_str
        Native.url_option_str(native, :host_str)
      end

      # Returns the parsed representation of the host for this URL, a Host,
      # or +nil+.
      #
      # Non-ASCII domain labels are Punycode-encoded per IDNA if this is the
      # host of a special URL, or percent encoded for non-special URLs.
      # Cannot-be-a-base URLs and some <tt>file:</tt> URLs don't have a
      # host. See also #host_str. Mirrors the crate's <tt>Url::host</tt>
      # ({src/lib.rs:1169-1207}[https://docs.rs/crate/url/2.5.9/source/src/lib.rs#1169-1207]).
      #
      # === Example
      #
      #   Ferro::Url::Url.parse("https://127.0.0.1/index.html").host
      #   # => #<data Ferro::Url::Host::Ipv4 address=#<IPAddr: IPv4:127.0.0.1/255.255.255.255>>
      #   Ferro::Url::Url.parse("data:text/plain,Stuff").host # => nil
      def host
        parts = Native.url_host(native)
        parts && Arguments.host(parts)
      end

      # If this URL has a host and it is a domain name (not an IP address),
      # returns it, or +nil+. Non-ASCII domains are Punycode-encoded per
      # IDNA if this is the host of a special URL, or percent encoded for
      # non-special URLs. Mirrors the crate's <tt>Url::domain</tt>
      # ({src/lib.rs:1209-1241}[https://docs.rs/crate/url/2.5.9/source/src/lib.rs#1209-1241]).
      #
      # === Example
      #
      #   Ferro::Url::Url.parse("https://127.0.0.1/").domain # => nil
      #   Ferro::Url::Url.parse("https://subdomain.example.com/").domain # => "subdomain.example.com"
      def domain
        Native.url_option_str(native, :domain)
      end

      # Returns the port number for this URL, if any, or +nil+.
      #
      # Note that default port numbers are never reflected by the
      # serialization; use #port_or_known_default if you want a default
      # port number returned. Mirrors the crate's <tt>Url::port</tt>
      # ({src/lib.rs:1243-1270}[https://docs.rs/crate/url/2.5.9/source/src/lib.rs#1243-1270]).
      #
      # === Example
      #
      #   Ferro::Url::Url.parse("https://example.com:443/").port # => nil
      #   Ferro::Url::Url.parse("ssh://example.com:22").port # => 22
      def port
        Native.url_port(native, false)
      end

      # Returns the port number for this URL, or the default port number if
      # it is known.
      #
      # This method only knows the default port number of the +http+,
      # +https+, +ws+, +wss+ and +ftp+ schemes. For URLs in these schemes,
      # this method always returns an Integer. For other schemes, it is the
      # same as #port. Mirrors the crate's <tt>Url::port_or_known_default</tt>
      # ({src/lib.rs:1272-1302}[https://docs.rs/crate/url/2.5.9/source/src/lib.rs#1272-1302]).
      #
      # === Example
      #
      #   Ferro::Url::Url.parse("foo://example.com").port_or_known_default # => nil
      #   Ferro::Url::Url.parse("https://example.com").port_or_known_default # => 443
      def port_or_known_default
        Native.url_port(native, true)
      end

      # Resolves a URL's host and port number to socket addresses, an Array
      # of Addrinfo.
      #
      # If the URL has the default port number of a scheme that is unknown
      # to the crate, the block provides an opportunity to supply the
      # actual port number, or +nil+. The crate calls it only for a URL with
      # a host and no port it knows, and without a block that answer is
      # +nil+.
      #
      # If the host is a domain, the system's resolver looks it up on a
      # separate thread while this one waits with Ruby's global VM lock
      # released, so other threads run meanwhile. Nothing can cancel the
      # lookup, but an interrupt (Ctrl-C, <tt>Thread#raise</tt>, +Timeout+)
      # ends the wait at once, and the lookup finishes alone, as
      # <tt>Addrinfo.getaddrinfo</tt> leaves its resolver thread. An
      # interrupt that arrives just as the lookup answers raises all the
      # same, and the addresses are lost, as what a Ruby IO has read is
      # lost to an interrupt that arrives as the read returns. If no thread
      # can start, the lookup runs on this thread instead, still with the
      # lock released, and an interrupt takes effect once it ends.
      #
      # The URL is read once, before the block runs, so the lookup uses the
      # URL as it was when this was called, even if the block changes it.
      # The crate reads it the same way, under one borrow (Rust's loan of a
      # value that nothing may change while it lasts).
      #
      # A failed lookup raises +IOError+ with its message: the crate's
      # <tt>No host name in the URL</tt> or <tt>No port number in the
      # URL</tt>, or the resolver's, such as <tt>failed to lookup address
      # information: Name or service not known</tt>. On Unix, a resolver
      # failure with an OS error (+EAI_SYSTEM+) raises that error's +Errno+
      # class. An exception the block raises reaches you unchanged; a block
      # that answers anything but an Integer or +nil+ raises +TypeError+,
      # and one outside 0 to 65535 +RangeError+
      # ({Exceptions}[rdoc-ref:Ferro::Url@Exceptions]). An IPv6 address
      # keeps its scope id, as an Addrinfo can, but not its flow label.
      # Mirrors the crate's
      # <tt>Url::socket_addrs</tt> ({src/lib.rs:1304-1365}[https://docs.rs/crate/url/2.5.9/source/src/lib.rs#1304-1365]).
      #
      # === Example
      #
      #   Ferro::Url::Url.parse("https://127.0.0.1/").socket_addrs # => [#<Addrinfo: 127.0.0.1:443>]
      #
      #   url = Ferro::Url::Url.parse("socks5://127.0.0.1")
      #   url.socket_addrs { url.scheme == "socks5" ? 1080 : nil } # => [#<Addrinfo: 127.0.0.1:1080>]
      def socket_addrs(&default_port_number)
        copy = Native.url_clone(native)
        port = (default_port_number&.call if Native.url_socket_addrs_asks_for_port(copy))
        Native.url_socket_addrs(copy, port).map do |ip, number, scope_id|
          Addrinfo.new(Socket.pack_sockaddr_in(number, scope_id.zero? ? ip : "#{ip}%#{scope_id}"))
        end
      end

      # Returns the path for this URL, as a percent-encoded ASCII string.
      #
      # For cannot-be-a-base URLs, this is an arbitrary string that doesn't
      # start with <tt>/</tt>. For other URLs, this starts with a
      # <tt>/</tt> slash and continues with slash-separated path segments.
      # Mirrors the crate's <tt>Url::path</tt> ({src/lib.rs:1367-1397}[https://docs.rs/crate/url/2.5.9/source/src/lib.rs#1367-1397]).
      #
      # === Example
      #
      #   Ferro::Url::Url.parse("https://example.com/api/versions?page=2").path # => "/api/versions"
      #   Ferro::Url::Url.parse("https://example.com/countries/việt nam").path # => "/countries/vi%E1%BB%87t%20nam"
      def path
        Native.url_str(native, :path)
      end

      # Unless this URL is cannot-be-a-base, returns an Enumerator of
      # <tt>/</tt> slash-separated path segments, each as a percent-encoded
      # ASCII string; returns +nil+ for cannot-be-a-base URLs.
      #
      # When an Enumerator is returned, it always yields at least one
      # string (which may be empty). It holds the segments as they were when
      # you called this, split all at once, so a later change to the URL
      # does not reach it, and a path of millions of segments costs its
      # whole length up front ({Cost}[rdoc-ref:Ferro::Url::Url@Cost]).
      # Mirrors the crate's <tt>Url::path_segments</tt>
      # ({src/lib.rs:1399-1444}[https://docs.rs/crate/url/2.5.9/source/src/lib.rs#1399-1444]).
      #
      # === Example
      #
      #   Ferro::Url::Url.parse("https://example.com/foo/bar").path_segments.to_a # => ["foo", "bar"]
      #   Ferro::Url::Url.parse("https://example.com").path_segments.to_a # => [""]
      #   Ferro::Url::Url.parse("data:text/plain,HelloWorld").path_segments # => nil
      def path_segments
        Native.url_path_segments(native)&.each
      end

      # Returns this URL's query string, if any, as a percent-encoded ASCII
      # string, or +nil+. Mirrors the crate's <tt>Url::query</tt>
      # ({src/lib.rs:1446-1482}[https://docs.rs/crate/url/2.5.9/source/src/lib.rs#1446-1482]).
      #
      # === Example
      #
      #   Ferro::Url::Url.parse("https://example.com/products?page=2").query # => "page=2"
      #   Ferro::Url::Url.parse("https://example.com/?country=español").query # => "country=espa%C3%B1ol"
      def query
        Native.url_option_str(native, :query)
      end

      # Parses the URL's query string, if any, as
      # <tt>application/x-www-form-urlencoded</tt> and returns a
      # FormUrlencoded::Parse of <tt>[key, value]</tt> pairs,
      # percent-decoded. It reads a copy of the query as it was when you
      # called this, and decodes one pair each time you ask for one, so
      # +find+ stops early where +to_a+ decodes them all
      # ({Cost}[rdoc-ref:Ferro::Url::Url@Cost]).
      # Mirrors the crate's <tt>Url::query_pairs</tt> ({src/lib.rs:1484-1510}[https://docs.rs/crate/url/2.5.9/source/src/lib.rs#1484-1510]).
      #
      # === Example
      #
      #   Ferro::Url::Url.parse("https://example.com/products?page=2&sort=desc").query_pairs.to_a
      #   # => [["page", "2"], ["sort", "desc"]]
      def query_pairs
        FormUrlencoded::Parse.__send__(:new, Native.url_query_pairs(native))
      end

      # Returns this URL's fragment identifier, if any, or +nil+.
      #
      # A fragment is the part of the URL after the <tt>#</tt> symbol. The
      # fragment is optional and, if present, contains a fragment
      # identifier that identifies a secondary resource, such as a section
      # heading of a document. In HTML, the fragment identifier is usually
      # the id attribute of an element that is scrolled to on load.
      # Browsers typically will not send the fragment portion of a URL to
      # the server.
      #
      # The fragment comes back as the URL holds it: the parser
      # percent-encodes a space and the few other characters a fragment
      # cannot hold, and leaves an escape the input already had, such as
      # <tt>%20</tt>, as it was. Decode it yourself to get the text.
      # Mirrors the crate's
      # <tt>Url::fragment</tt> ({src/lib.rs:1512-1549}[https://docs.rs/crate/url/2.5.9/source/src/lib.rs#1512-1549]).
      #
      # === Example
      #
      #   Ferro::Url::Url.parse("https://example.com/data.csv#row=4").fragment # => "row=4"
      #   Ferro::Url::Url.parse("https://example.com/guide#getting started%21").fragment # => "getting%20started%21"
      #   Ferro::Url::Url.parse("https://example.com/guide").fragment # => nil
      def fragment
        Native.url_option_str(native, :fragment)
      end

      # Changes this URL's fragment identifier, or removes it for +nil+.
      # The crate percent-encodes what a fragment cannot hold, such as a
      # space, and keeps the rest as given: a leading <tt>#</tt> becomes
      # part of the fragment, and <tt>""</tt> leaves an empty one.
      #
      # Raises +FrozenError+ on a frozen Url
      # ({Copies and frozen URLs}[rdoc-ref:Ferro::Url::Url@Copies+and+frozen+URLs]),
      # and +EncodingError+ or +TypeError+ if +fragment+ is neither +nil+
      # nor UTF-8 text ({Exceptions}[rdoc-ref:Ferro::Url@Exceptions]). Mirrors the
      # crate's <tt>Url::set_fragment</tt>
      # ({src/lib.rs:1558-1596}[https://docs.rs/crate/url/2.5.9/source/src/lib.rs#1558-1596]).
      #
      # [fragment] String, read as UTF-8 text ({Text arguments}[rdoc-ref:Ferro::Url::Url@Text+arguments]),
      #            or +nil+.
      #
      # === Examples
      #
      #   url = Ferro::Url::Url.parse("https://example.com/data.csv")
      #   url.set_fragment("cell=4,1-6,2")
      #   url.as_str # => "https://example.com/data.csv#cell=4,1-6,2"
      #   url.set_fragment(nil)
      #   url.as_str # => "https://example.com/data.csv"
      #
      # An empty String keeps the <tt>#</tt>, which +nil+ removes:
      #
      #   url.set_fragment("")
      #   url.as_str # => "https://example.com/data.csv#"
      #   url.fragment # => ""
      #
      # Pass the fragment without its <tt>#</tt>:
      #
      #   # Wrong: the # becomes part of the fragment.
      #   url.set_fragment("#top")
      #   url.as_str # => "https://example.com/data.csv##top"
      #
      #   # Right: leave the # out.
      #   url.set_fragment("top")
      #   url.as_str # => "https://example.com/data.csv#top"
      def set_fragment(fragment)
        writable!
        Native.url_set_option_str(native, :set_fragment, fragment)
      end

      # Changes this URL's query string, or removes it for +nil+. The crate
      # percent-encodes what a query cannot hold, such as a space or a
      # <tt>#</tt>, and keeps the rest as given: a leading <tt>?</tt>
      # becomes part of the query, and <tt>""</tt> leaves an empty one.
      #
      # Raises +FrozenError+ on a frozen Url
      # ({Copies and frozen URLs}[rdoc-ref:Ferro::Url::Url@Copies+and+frozen+URLs]),
      # and +EncodingError+ or +TypeError+ if +query+ is neither +nil+ nor
      # UTF-8 text ({Exceptions}[rdoc-ref:Ferro::Url@Exceptions]). Mirrors the crate's
      # <tt>Url::set_query</tt>
      # ({src/lib.rs:1616-1666}[https://docs.rs/crate/url/2.5.9/source/src/lib.rs#1616-1666]).
      #
      # [query] String, read as UTF-8 text ({Text arguments}[rdoc-ref:Ferro::Url::Url@Text+arguments]),
      #         or +nil+.
      #
      # === Examples
      #
      #   url = Ferro::Url::Url.parse("https://example.com/products")
      #   url.set_query("page=2")
      #   url.as_str # => "https://example.com/products?page=2"
      #
      # An empty String and +nil+ differ: the first leaves an empty query
      # and its <tt>?</tt>, the second removes both.
      #
      #   url.set_query("")
      #   url.as_str # => "https://example.com/products?"
      #   url.query # => ""
      #   url.set_query(nil)
      #   url.as_str # => "https://example.com/products"
      #   url.query # => nil
      #
      # Pass the query without its <tt>?</tt>:
      #
      #   # Wrong: the ? becomes part of the query.
      #   url.set_query("?page=2")
      #   url.as_str # => "https://example.com/products??page=2"
      def set_query(query)
        writable!
        Native.url_set_option_str(native, :set_query, query)
      end

      # Manipulates this URL's query string, viewed as a sequence of
      # name/value pairs in <tt>application/x-www-form-urlencoded</tt>
      # syntax. The serializer, a FormUrlencoded::Serializer over a
      # UrlQuery, has a method-chaining API.
      #
      # Calling it gives the URL a query, empty if it had none, as the
      # crate's does: <tt>http://a/b#f</tt> becomes <tt>http://a/b?#f</tt>.
      # Note: <tt>url.query_pairs_mut.clear</tt> is equivalent to
      # <tt>url.set_query("")</tt>, not <tt>url.set_query(nil)</tt>.
      # Raises +FrozenError+ on a frozen Url
      # (see
      # {Copies and frozen URLs}[rdoc-ref:Ferro::Url::Url@Copies+and+frozen+URLs]
      # and {Exceptions}[rdoc-ref:Ferro::Url@Exceptions]).
      #
      # With a block, the block gets the serializer and the method returns
      # the block's value. When the block ends, however it ends, the
      # serializer is used up, and any later call on it raises +IOError+, as
      # a closed IO does. Without a block the method returns the serializer,
      # to chain calls on. Either way each call changes the URL at once, and
      # the URL is whole between calls.
      #
      # In Rust the serializer borrows the URL (holds the only right to
      # change it) until the end of its scope, where dropping it (ending its
      # life) finishes the change. The block stands for that scope, and the
      # form without a block for Rust's temporary in
      # <tt>url.query_pairs_mut().append_pair(...)</tt>, a value that lives
      # to the end of its statement.
      # Mirrors the crate's <tt>Url::query_pairs_mut</tt>
      # ({src/lib.rs:1668-1718}[https://docs.rs/crate/url/2.5.9/source/src/lib.rs#1668-1718]).
      #
      # === Examples
      #
      #   url = Ferro::Url::Url.parse("https://example.net?lang=fr#nav")
      #   url.query_pairs_mut.append_pair("foo", "bar")
      #   url.query # => "lang=fr&foo=bar"
      #   url.as_str # => "https://example.net/?lang=fr&foo=bar#nav"
      #
      #   url.query_pairs_mut do |query|
      #     query.clear.append_pair("foo", "bar & baz").append_pair("saisons", "Été+hiver")
      #   end
      #   url.query # => "foo=bar+%26+baz&saisons=%C3%89t%C3%A9%2Bhiver"
      def query_pairs_mut
        writable!
        Native.url_query_pairs_mut(native, [:none], nil)
        serializer = FormUrlencoded::Serializer.__send__(:over_url_query, UrlQuery.__send__(:new, self))
        return serializer unless block_given?

        begin
          yield serializer
        ensure
          serializer.__send__(:drop)
        end
      end

      # Changes this URL's path. It percent-encodes the given string if it's
      # not already percent-encoded: a space, and a <tt>?</tt> or
      # <tt>#</tt>, which would otherwise start a query or a fragment,
      # become escapes, and a <tt>%</tt> escape stays as given. On a URL
      # with a host, a path that does not start with <tt>/</tt> gets one,
      # and <tt>.</tt> and <tt>..</tt> segments are resolved.
      #
      # Raises +FrozenError+ on a frozen Url
      # ({Copies and frozen URLs}[rdoc-ref:Ferro::Url::Url@Copies+and+frozen+URLs]),
      # and +EncodingError+ or +TypeError+ if +path+ is not UTF-8 text
      # ({Exceptions}[rdoc-ref:Ferro::Url@Exceptions]). Mirrors the crate's
      # <tt>Url::set_path</tt> ({src/lib.rs:1731-1789}[https://docs.rs/crate/url/2.5.9/source/src/lib.rs#1731-1789]).
      #
      # [path] String, read as UTF-8 text ({Text arguments}[rdoc-ref:Ferro::Url::Url@Text+arguments]).
      #
      # === Examples
      #
      #   url = Ferro::Url::Url.parse("https://example.com")
      #   url.set_path("api/some comments")
      #   url.as_str # => "https://example.com/api/some%20comments"
      #
      #   url.set_path("/docs/../api/v1?page=2")
      #   url.as_str # => "https://example.com/api/v1%3Fpage=2"
      #
      # An empty path is <tt>/</tt> on a URL of a special scheme such as
      # +https+, and empty on one of another scheme:
      #
      #   url.set_path("")
      #   url.as_str # => "https://example.com/"
      #
      #   other = Ferro::Url::Url.parse("ssh://example.com/home")
      #   other.set_path("")
      #   other.as_str # => "ssh://example.com"
      def set_path(path)
        writable!
        Native.url_set_path(native, path)
      end

      # Returns a PathSegmentsMut with methods to manipulate this URL's path
      # segments.
      #
      # Raises Error if this URL is cannot-be-a-base, such as a
      # <tt>mailto:</tt> URL, and +FrozenError+ on a frozen Url
      # (see
      # {Copies and frozen URLs}[rdoc-ref:Ferro::Url::Url@Copies+and+frozen+URLs]
      # and {Exceptions}[rdoc-ref:Ferro::Url@Exceptions]).
      #
      # With a block, the block gets the PathSegmentsMut and the method
      # returns the block's value. When the block ends, however it ends,
      # the PathSegmentsMut is used up, and any later call on it raises
      # +IOError+, as a closed IO does. Without a block the method returns
      # the PathSegmentsMut, to chain calls on. Either way each call changes
      # the URL at once, and the URL is whole between calls.
      #
      # In Rust the PathSegmentsMut borrows the URL (holds the only right to
      # change it) until the end of its scope, where dropping it (ending its
      # life) finishes the change. The block stands for that scope, and the
      # form without a block for Rust's temporary in
      # <tt>url.path_segments_mut()?.pop()</tt>, a value that lives to the
      # end of its statement. Mirrors the crate's
      # <tt>Url::path_segments_mut</tt>
      # ({src/lib.rs:1791-1801}[https://docs.rs/crate/url/2.5.9/source/src/lib.rs#1791-1801]).
      #
      # === Examples
      #
      #   url = Ferro::Url::Url.parse("http://example.net/foo/index.html")
      #   url.path_segments_mut.pop.push("img").push("2/100%.png")
      #   url.as_str # => "http://example.net/foo/img/2%2F100%25.png"
      #
      #   url.path_segments_mut { |path| path.clear.push("logout") }
      #   url.as_str # => "http://example.net/logout"
      #
      #   Ferro::Url::Url.parse("mailto:me@example.com").path_segments_mut # raises Ferro::Url::Error
      def path_segments_mut
        writable!
        Native.url_path_segments_mut(native, [:none])
        segments = PathSegmentsMut.__send__(:new, self)
        return segments unless block_given?

        begin
          yield segments
        ensure
          segments.__send__(:drop)
        end
      end

      # Changes this URL's port number, or removes it for +nil+.
      #
      # Note that default port numbers are not reflected in the
      # serialization: setting 443 on an +https+ URL removes its port, and
      # #port then answers +nil+. A Float is truncated to an Integer, as
      # <tt>1.9</tt> sets port 1.
      #
      # Raises Error, and changes nothing, if this URL is cannot-be-a-base,
      # does not have a host, or has the +file+ scheme. Raises +RangeError+
      # for a number outside 0 to 65535, +TypeError+ for anything but a
      # number or +nil+, such as the String <tt>"80"</tt>, and
      # +FrozenError+ on a frozen Url
      # (see
      # {Copies and frozen URLs}[rdoc-ref:Ferro::Url::Url@Copies+and+frozen+URLs]
      # and {Exceptions}[rdoc-ref:Ferro::Url@Exceptions]). Mirrors the crate's
      # <tt>Url::set_port</tt> ({src/lib.rs:1818-1897}[https://docs.rs/crate/url/2.5.9/source/src/lib.rs#1818-1897]).
      #
      # [port] Integer from 0 to 65535, or +nil+.
      #
      # === Examples
      #
      #   url = Ferro::Url::Url.parse("ssh://example.net:2048/")
      #   url.set_port(4096)
      #   url.as_str # => "ssh://example.net:4096/"
      #   url.set_port(nil)
      #   url.as_str # => "ssh://example.net/"
      #
      #   https = Ferro::Url::Url.parse("https://example.net:8443/")
      #   https.set_port(443)
      #   https.as_str # => "https://example.net/"
      #   https.port # => nil
      #
      #   url.set_port(70000) # raises RangeError: fixnum too big to convert into `u16`
      #   url.set_port("80") # raises TypeError: no implicit conversion of String into Integer
      #   Ferro::Url::Url.parse("mailto:rms@example.net").set_port(80)
      #   # raises Ferro::Url::Error: url::Url::set_port returned Err(())
      def set_port(port)
        writable!
        Native.url_set_port(native, port)
      end

      # Changes this URL's host.
      #
      # Removing the host (calling this with +nil+) will also remove any
      # username, password, and port number. A URL of a special scheme,
      # such as +https+, cannot lose its host, so +nil+ or <tt>""</tt>
      # raises ParseError::EmptyHost there. The crate parses +host+ as a
      # host alone: a <tt>:port</tt> after it is dropped, and the port
      # stays as it was. Non-ASCII domains become Punycode on a special
      # URL.
      #
      # Raises a ParseError variant if this URL is cannot-be-a-base
      # (ParseError::SetHostOnCannotBeABaseUrl) or +host+ does not parse,
      # +EncodingError+ or +TypeError+ if +host+ is neither +nil+ nor
      # UTF-8 text, and +FrozenError+ on a frozen Url
      # (see
      # {Copies and frozen URLs}[rdoc-ref:Ferro::Url::Url@Copies+and+frozen+URLs]
      # and {Exceptions}[rdoc-ref:Ferro::Url@Exceptions]). Mirrors the crate's
      # <tt>Url::set_host</tt> ({src/lib.rs:1938-2082}[https://docs.rs/crate/url/2.5.9/source/src/lib.rs#1938-2082]).
      #
      # [host] String, read as UTF-8 text ({Text arguments}[rdoc-ref:Ferro::Url::Url@Text+arguments]),
      #        or +nil+.
      #
      # === Examples
      #
      #   url = Ferro::Url::Url.parse("https://example.net")
      #   url.set_host("rust-lang.org")
      #   url.as_str # => "https://rust-lang.org/"
      #   url.set_host("bücher.example")
      #   url.as_str # => "https://xn--bcher-kva.example/"
      #
      #   url = Ferro::Url::Url.parse("foo://user@example.net:8080/a")
      #   url.set_host(nil)
      #   url.as_str # => "foo:/a"
      #
      #   Ferro::Url::Url.parse("https://example.net").set_host("")
      #   # raises Ferro::Url::ParseError::EmptyHost: empty host
      #
      # Set a port with #set_port, not as part of the host:
      #
      #   # Wrong: the crate drops ":8080", and the URL keeps no port.
      #   url = Ferro::Url::Url.parse("https://example.net")
      #   url.set_host("example.com:8080")
      #   url.as_str # => "https://example.com/"
      #
      #   # Right: set the port with set_port.
      #   url.set_port(8080)
      #   url.as_str # => "https://example.com:8080/"
      def set_host(host)
        writable!
        Native.url_set_host(native, host)
      end

      # Changes this URL's host to the given IP address. Compared to
      # #set_host, this skips the host parser.
      #
      # Raises Error, and changes nothing, if this URL is cannot-be-a-base.
      # Raises +TypeError+ if +address+ is not an IPAddr, such as the
      # String <tt>"127.0.0.1"</tt>, and +FrozenError+ on a frozen Url
      # (see
      # {Copies and frozen URLs}[rdoc-ref:Ferro::Url::Url@Copies+and+frozen+URLs]
      # and {Exceptions}[rdoc-ref:Ferro::Url@Exceptions]). Mirrors the crate's
      # <tt>Url::set_ip_host</tt> ({src/lib.rs:2127-2176}[https://docs.rs/crate/url/2.5.9/source/src/lib.rs#2127-2176]).
      #
      # [address] IPAddr, IPv4 or IPv6.
      #
      # === Examples
      #
      #   url = Ferro::Url::Url.parse("http://example.com")
      #   url.set_ip_host(IPAddr.new("127.0.0.1"))
      #   url.as_str # => "http://127.0.0.1/"
      #   url.set_ip_host(IPAddr.new("::1"))
      #   url.as_str # => "http://[::1]/"
      #
      #   url.set_ip_host("127.0.0.1")
      #   # raises TypeError: wrong argument type String (expected IPAddr)
      def set_ip_host(address)
        writable!
        raise TypeError, "wrong argument type #{address.class} (expected IPAddr)" unless address.is_a?(IPAddr)

        Native.url_set_ip_host(native, address.ipv4? ? 4 : 6, address.to_i)
      end

      # Changes this URL's password, or removes it for +nil+ or <tt>""</tt>.
      # The crate percent-encodes what a password cannot hold, such as
      # <tt>@</tt>, <tt>:</tt>, and <tt>/</tt>. A URL with no username gets
      # an empty one before the password.
      #
      # Raises Error, and changes nothing, if this URL is cannot-be-a-base
      # or does not have a host. Raises +EncodingError+ or +TypeError+ if
      # +password+ is neither +nil+ nor UTF-8 text, and
      # +FrozenError+ on a frozen Url
      # (see
      # {Copies and frozen URLs}[rdoc-ref:Ferro::Url::Url@Copies+and+frozen+URLs]
      # and {Exceptions}[rdoc-ref:Ferro::Url@Exceptions]). Mirrors the crate's
      # <tt>Url::set_password</tt> ({src/lib.rs:2178-2261}[https://docs.rs/crate/url/2.5.9/source/src/lib.rs#2178-2261]).
      #
      # [password] String, read as UTF-8 text ({Text arguments}[rdoc-ref:Ferro::Url::Url@Text+arguments]),
      #            or +nil+.
      #
      # === Examples
      #
      #   url = Ferro::Url::Url.parse("ftp://user1:secret1@example.com")
      #   url.set_password("secret_password")
      #   url.password # => "secret_password"
      #   url.set_password("p@ss:w/rd")
      #   url.as_str # => "ftp://user1:p%40ss%3Aw%2Frd@example.com/"
      #
      # +nil+ and <tt>""</tt> both remove the password:
      #
      #   url.set_password("")
      #   url.as_str # => "ftp://user1@example.com/"
      #   url.password # => nil
      #
      #   url = Ferro::Url::Url.parse("ftp://user1:secret1@example.com")
      #   url.set_password(nil)
      #   url.as_str # => "ftp://user1@example.com/"
      #
      #   anonymous = Ferro::Url::Url.parse("ftp://example.com/")
      #   anonymous.set_password("secret")
      #   anonymous.as_str # => "ftp://:secret@example.com/"
      def set_password(password)
        writable!
        Native.url_set_password(native, password)
      end

      # Changes this URL's username. The crate percent-encodes what a
      # username cannot hold, such as a space or <tt>@</tt>. <tt>""</tt>
      # removes the username, and a URL that has a password keeps it after
      # an empty username.
      #
      # Raises Error, and changes nothing, if this URL is cannot-be-a-base
      # or does not have a host. Raises +EncodingError+ or +TypeError+ if
      # +username+ is not UTF-8 text, +nil+ included, and
      # +FrozenError+ on a frozen Url
      # (see
      # {Copies and frozen URLs}[rdoc-ref:Ferro::Url::Url@Copies+and+frozen+URLs]
      # and {Exceptions}[rdoc-ref:Ferro::Url@Exceptions]). Mirrors the crate's
      # <tt>Url::set_username</tt> ({src/lib.rs:2263-2348}[https://docs.rs/crate/url/2.5.9/source/src/lib.rs#2263-2348]).
      #
      # [username] String, read as UTF-8 text ({Text arguments}[rdoc-ref:Ferro::Url::Url@Text+arguments]).
      #
      # === Examples
      #
      #   url = Ferro::Url::Url.parse("ftp://:secre1@example.com/")
      #   url.set_username("user1")
      #   url.as_str # => "ftp://user1:secre1@example.com/"
      #
      #   url.set_username("")
      #   url.as_str # => "ftp://:secre1@example.com/"
      #
      #   url = Ferro::Url::Url.parse("ftp://user1@example.com/")
      #   url.set_username("")
      #   url.as_str # => "ftp://example.com/"
      #
      #   url.set_username(nil) # raises TypeError: no implicit conversion of nil into String
      def set_username(username)
        writable!
        Native.url_set_str(native, :set_username, username)
      end

      # Changes this URL's scheme. The crate lowercases it, and ignores a
      # <tt>:</tt> after it. A port that is the new scheme's default
      # leaves the serialization.
      #
      # It does nothing and raises Error under the following circumstances:
      #
      # - If the new scheme is not in <tt>[a-zA-Z][a-zA-Z0-9+.-]+</tt>
      # - If this URL is cannot-be-a-base and the new scheme is one of
      #   +http+, +https+, +ws+, +wss+, +ftp+ or +file+
      # - If either the old or new scheme is a special scheme (+http+,
      #   +https+, +ws+, +wss+, +ftp+ or +file+) and the other is not
      # - If the new scheme is +file+ and this URL includes credentials or
      #   has a non-null port
      # - If this URL's scheme is +file+ and its host is empty or null
      #
      # It also raises +EncodingError+ or +TypeError+ if +scheme+ is not
      # UTF-8 text, and +FrozenError+ on a frozen Url
      # (see
      # {Copies and frozen URLs}[rdoc-ref:Ferro::Url::Url@Copies+and+frozen+URLs]
      # and {Exceptions}[rdoc-ref:Ferro::Url@Exceptions]). See also the URL
      # specification's section on legal scheme state overrides
      # (https://url.spec.whatwg.org/#scheme-state). Mirrors the crate's
      # <tt>Url::set_scheme</tt> ({src/lib.rs:2350-2510}[https://docs.rs/crate/url/2.5.9/source/src/lib.rs#2350-2510]).
      #
      # [scheme] String, read as UTF-8 text ({Text arguments}[rdoc-ref:Ferro::Url::Url@Text+arguments]).
      #
      # === Examples
      #
      #   url = Ferro::Url::Url.parse("https://example.net")
      #   url.set_scheme("http")
      #   url.as_str # => "http://example.net/"
      #
      #   url = Ferro::Url::Url.parse("http://example.net:443/")
      #   url.set_scheme("HTTPS")
      #   url.as_str # => "https://example.net/"
      #
      #   Ferro::Url::Url.parse("foo://example.net").set_scheme("https")
      #   # raises Ferro::Url::Error: url::Url::set_scheme returned Err(())
      def set_scheme(scheme)
        writable!
        Native.url_set_str(native, :set_scheme, scheme)
      end

      # Assuming the URL is in the +file+ scheme or similar, converts its
      # path to an absolute path, a String.
      #
      # Note: this does not actually check the URL's scheme, and may give
      # nonsensical results for other schemes. It is the user's
      # responsibility to check the URL's scheme before calling this.
      #
      # On Unix the result is the percent-decoded path. On Windows it is a
      # path with backslashes, and a host other than <tt>localhost</tt>
      # becomes a UNC prefix.
      #
      # Raises Error if the URL is cannot-be-a-base, if the host is neither
      # empty nor <tt>"localhost"</tt> (except on Windows, where
      # <tt>file:</tt> URLs may have a non-local host), or, on Windows, if
      # the path does not start with a drive such as <tt>C:</tt> or a
      # percent-decoded segment is not UTF-8
      # ({Exceptions}[rdoc-ref:Ferro::Url@Exceptions]). The crate's documentation also
      # says it refuses a percent-decoded NUL byte, but 2.5.9 does not
      # check: the NUL stays in the path. Mirrors the crate's
      # <tt>Url::to_file_path</tt> ({src/lib.rs:2693-2757}[https://docs.rs/crate/url/2.5.9/source/src/lib.rs#2693-2757]).
      #
      # === Examples
      #
      # On Unix:
      #
      #   Ferro::Url::Url.parse("file:///tmp/my%20file.txt").to_file_path # => "/tmp/my file.txt"
      #   Ferro::Url::Url.parse("file://localhost/tmp/foo.txt").to_file_path # => "/tmp/foo.txt"
      #   Ferro::Url::Url.parse("file://server/share/foo.txt").to_file_path
      #   # raises Ferro::Url::Error: url::Url::to_file_path returned Err(())
      #
      # On Windows:
      #
      #   Ferro::Url::Url.parse("file:///C:/Users/me/notes.txt").to_file_path # => "C:\\Users\\me\\notes.txt"
      #   Ferro::Url::Url.parse("file://server/share/notes.txt").to_file_path # => "\\\\server\\share\\notes.txt"
      def to_file_path
        Native.url_to_file_path(native)
      end

      # Slices the serialization by a Range of Position values: endless
      # (<tt>url[Position::BeforePath..]</tt>), beginless
      # (<tt>url[...Position::AfterQuery]</tt>), bounded and exclusive
      # (<tt>url[Position::BeforeHost...Position::AfterPort]</tt>), or
      # <tt>url[nil..nil]</tt> for the whole serialization.
      #
      # A bounded or beginless inclusive (<tt>..</tt>) range raises
      # +TypeError+, since the crate slices by exclusive ranges only. A
      # range whose start falls after its end in the serialization raises
      # +RangeError+ with Rust's message, where Rust's slicing would panic
      # (crash the program). A range of anything but Position values raises
      # +TypeError+ ({Exceptions}[rdoc-ref:Ferro::Url@Exceptions]). A range
      # over a part the URL lacks, such as a query it does not have, gives
      # <tt>""</tt>.
      #
      # Mirrors the crate's +Index+ impls (what Rust's <tt>[]</tt> calls)
      # ({src/slicing.rs:13-39}[https://docs.rs/crate/url/2.5.9/source/src/slicing.rs#13-39]).
      #
      # [range] Range of Position values, either end +nil+.
      #
      # === Examples
      #
      #   url = Ferro::Url::Url.parse("https://example.com/a?b#c")
      #   url[...Ferro::Url::Position::AfterQuery] # => "https://example.com/a?b"
      #   url[Ferro::Url::Position::BeforePath...Ferro::Url::Position::AfterQuery] # => "/a?b"
      #
      #   plain = Ferro::Url::Url.parse("https://example.com/a")
      #   plain[Ferro::Url::Position::BeforeQuery...Ferro::Url::Position::AfterQuery] # => ""
      #
      # Use an exclusive range (<tt>...</tt>), with its start before its
      # end:
      #
      #   # Wrong: the crate has no inclusive slice.
      #   url[Ferro::Url::Position::BeforePath..Ferro::Url::Position::AfterQuery]
      #   # raises TypeError: url has no Index<RangeInclusive<Position>>; use an exclusive range (...)
      #
      #   # Wrong: the start falls after the end.
      #   url[Ferro::Url::Position::AfterPath...Ferro::Url::Position::BeforeHost]
      #   # raises RangeError: byte range starts at 21 but ends at 8
      def [](range)
        raise TypeError, "wrong argument type #{range.class} (expected a Range of Positions)" unless range.is_a?(Range)

        first = range.begin
        last = range.end
        unless [first, last].all? { |position| position.nil? || position.is_a?(Position) }
          raise TypeError, "a Url slices by Position, not #{[first, last].reject(&:nil?).map(&:class).uniq.join(', ')}"
        end
        if last && !range.exclude_end?
          inclusive = first ? "RangeInclusive" : "RangeToInclusive"
          raise TypeError, "url has no Index<#{inclusive}<Position>>; use an exclusive range (...)"
        end

        Native.url_slice(native, first&.__send__(:name), last&.__send__(:name))
      end

      # Whether +other+ is a Url with the same serialization, as the crate's
      # +PartialEq+ (what Rust's <tt>==</tt> calls) compares
      # ({src/lib.rs:2827-2836}[https://docs.rs/crate/url/2.5.9/source/src/lib.rs#2827-2836]).
      #
      # [other] Object.
      #
      # === Example
      #
      #   Ferro::Url::Url.parse("https://example.net") == Ferro::Url::Url.parse("https://example.net/") # => true
      def ==(other)
        other.is_a?(Url) && as_str == other.as_str
      end

      alias eql? ==

      # Orders URLs by their serialization, as the crate's +Ord+ (Rust's
      # ordering, which <tt><</tt> and +sort+ use) does
      # ({src/lib.rs:2838-2852}[https://docs.rs/crate/url/2.5.9/source/src/lib.rs#2838-2852]).
      # +nil+ for anything but a Url.
      #
      # [other] Object.
      #
      # === Example
      #
      #   Ferro::Url::Url.parse("http://a/") < Ferro::Url::Url.parse("http://b/") # => true
      def <=>(other)
        as_str <=> other.as_str if other.is_a?(Url)
      end

      # Hashes by the serialization, as the crate's +Hash+ (what a Rust hash
      # map uses) does
      # ({src/lib.rs:2854-2863}[https://docs.rs/crate/url/2.5.9/source/src/lib.rs#2854-2863]).
      #
      # === Example
      #
      #   { Ferro::Url::Url.parse("https://example.net") => 1 }[Ferro::Url::Url.parse("https://example.net/")] # => 1
      def hash
        [Url, as_str].hash
      end

      # Freezes this Url and its native URL, so the native URL refuses
      # every change, even when reached through another Url.
      #
      # === Example
      #
      #   Ferro::Url::Url.parse("https://example.net").freeze.frozen? # => true
      def freeze
        @native.freeze
        super
      end

      # Holds +native+, a native URL.
      private def initialize_native(native)
        @native = native
      end

      # +dup+ and +clone+ copy the native URL, as the crate's +Clone+ does.
      private def initialize_copy(source)
        super
        @native = Native.url_clone(source.__send__(:native))
      end

      # +clone+ freezes the copy's native URL when the copy will be frozen,
      # which Ruby does without calling #freeze.
      private def initialize_clone(source, freeze: nil)
        super
        @native.freeze if freeze || (freeze.nil? && source.frozen?)
      end

      # The native URL, for the native layer, once a Url that Url#into_string
      # consumed refuses every use.
      private def native
        raise IOError, "#{self.class} consumed by Url#into_string" if @consumed

        @native
      end

      # Refuses to change a frozen Url, as Ruby refuses to change any frozen
      # object.
      private def writable!
        raise FrozenError.new("can't modify frozen #{self.class}: #{inspect}", receiver: self) if frozen?
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
