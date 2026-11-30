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
    # SPDX-SnippetComment: PathSegmentsMut, its methods, and their docs from
    #   url 2.5.9 src/path_segments.rs:14-267
    #++

    # Exposes methods to manipulate the path of a URL that is not
    # cannot-be-a-base.
    #
    # Editing a path as a string means splitting on slashes, encoding each
    # new segment, and keeping the query and fragment out of the way. One
    # unencoded <tt>/</tt> or <tt>%</tt> in a segment changes which
    # resource the URL points to.
    #
    # The path always starts with a <tt>/</tt> slash, and is made of
    # slash-separated segments. There is always at least one segment
    # (which may be the empty string). Url#path_segments_mut returns one of
    # these, or yields it to a block, and each method changes the URL at
    # once and returns +self+, so calls chain. Between calls you may read
    # the URL and change it through its other methods. One given to a
    # block is spent when the block ends: every method then raises
    # +IOError+, as a closed IO does. Every method that changes the path
    # raises FrozenError once the Url is frozen, even if it was not when
    # this value was made ({Exceptions}[rdoc-ref:Ferro::Url@Exceptions]).
    #
    # Each call rewrites the URL's text from the path on, in time in
    # proportion to the URL's length, with Ruby's global VM lock held. It
    # also keeps a frozen copy of its segments for #debug as long as this
    # value lives, so a long-lived one that takes many calls holds memory
    # for all of them: one #extend with every segment costs one rewrite
    # and one record.
    #
    # In Rust the value borrows the URL, which means no other code may use
    # the URL until the value is dropped (goes out of scope). The
    # {the url crate}[rdoc-ref:Ferro::Url@The+url+crate] takes the query and fragment off
    # the URL when it makes the value, and puts them back when the value
    # is dropped. Here each call does both, so the URL is whole between
    # calls, and the block's end stands for the drop.
    #
    # Mirrors the crate's +PathSegmentsMut+ ({src/path_segments.rs:14-267}[https://docs.rs/crate/url/2.5.9/source/src/path_segments.rs#14-267]).
    #
    # === Example
    #
    #   url = Ferro::Url::Url.parse("http://example.net/foo/index.html")
    #   url.path_segments_mut.pop.push("img").push("2/100%.png")
    #   url.as_str # => "http://example.net/foo/img/2%2F100%25.png"
    class PathSegmentsMut
      private_class_method :new

      # Holds +url+, the Url whose path it changes, a copy of it as it is
      # now, and no operations yet, for #debug.
      #
      # [url] Url.
      def initialize(url)
        @url = url
        @start = Native.url_clone(Arguments.native(url))
        @operations = []
        @dropped = false
      end

      # Removes all segments in the path, leaving the minimal
      # <tt>url.path == "/"</tt>. Mirrors the crate's
      # <tt>PathSegmentsMut::clear</tt> ({src/path_segments.rs:78-104}[https://docs.rs/crate/url/2.5.9/source/src/path_segments.rs#78-104]).
      #
      # === Example
      #
      #   url = Ferro::Url::Url.parse("https://github.com/servo/rust-url/")
      #   url.path_segments_mut.clear.push("logout")
      #   url.as_str # => "https://github.com/logout"
      def clear
        run([:clear])
      end

      # Removes the last segment of this URL's path if it is empty, except
      # if there was only one segment to begin with. In other words, removes
      # one path trailing slash, if any, unless it is also the initial slash
      # (so this does nothing if <tt>url.path == "/"</tt>). Mirrors the crate's
      # <tt>PathSegmentsMut::pop_if_empty</tt>
      # ({src/path_segments.rs:106-146}[https://docs.rs/crate/url/2.5.9/source/src/path_segments.rs#106-146]).
      #
      # === Example
      #
      #   url = Ferro::Url::Url.parse("https://github.com/servo/rust-url/")
      #   url.path_segments_mut.pop_if_empty.push("pulls")
      #   url.as_str # => "https://github.com/servo/rust-url/pulls"
      def pop_if_empty
        run([:pop_if_empty])
      end

      # Removes the last segment of this URL's path. If the path only has
      # one segment, makes it empty such that <tt>url.path == "/"</tt>.
      # Mirrors the crate's <tt>PathSegmentsMut::pop</tt>
      # ({src/path_segments.rs:148-164}[https://docs.rs/crate/url/2.5.9/source/src/path_segments.rs#148-164]).
      #
      # === Example
      #
      #   url = Ferro::Url::Url.parse("https://example.net/a/b")
      #   url.path_segments_mut.pop
      #   url.path # => "/a"
      def pop
        run([:pop])
      end

      # Appends the given segment at the end of this URL's path, encoded
      # and separated as #extend says: a <tt>/</tt> or <tt>%</tt> in it is
      # encoded, a <tt>"."</tt> or <tt>".."</tt> is ignored, and an empty
      # one adds a trailing slash.
      #
      # The segment is read as UTF-8 text: a String in another encoding is
      # converted first. +nil+ or an Integer raises TypeError, and invalid
      # bytes, or a binary String with a byte over 127, raise
      # EncodingError, before the URL changes
      # ({Exceptions}[rdoc-ref:Ferro::Url@Exceptions]). Mirrors the crate's
      # <tt>PathSegmentsMut::push</tt> ({src/path_segments.rs:166-173}[https://docs.rs/crate/url/2.5.9/source/src/path_segments.rs#166-173]).
      #
      # [segment] String.
      #
      # A path with a trailing slash ends in an empty segment, so a push
      # there leaves two slashes; call #pop_if_empty first.
      #
      # === Examples
      #
      #   # Wrong: the trailing slash's empty segment stays, giving "//".
      #   url = Ferro::Url::Url.parse("https://github.com/servo/rust-url/")
      #   url.path_segments_mut.push("pulls")
      #   url.as_str # => "https://github.com/servo/rust-url//pulls"
      #
      #   url = Ferro::Url::Url.parse("https://github.com/servo/rust-url/")
      #   url.path_segments_mut.pop_if_empty.push("pulls")
      #   url.as_str # => "https://github.com/servo/rust-url/pulls"
      #
      #   url = Ferro::Url::Url.parse("https://example.net/files")
      #   url.path_segments_mut.push("2/100%.png")
      #   url.as_str # => "https://example.net/files/2%2F100%25.png"
      def push(segment)
        run([:push, segment])
      end

      # Appends each segment from the given Enumerable at the end of this
      # URL's path.
      #
      # Each segment is percent-encoded like in Url.parse or Url#join,
      # except that <tt>%</tt> and <tt>/</tt> characters are also encoded
      # (to <tt>%25</tt> and <tt>%2F</tt>). This is unlike Url.parse, where
      # <tt>%</tt> is left as-is in case some of the input is already
      # percent-encoded, and <tt>/</tt> denotes a path segment separator.
      #
      # Note that, in addition to slashes between new segments, this always
      # adds a slash between the existing path and the new segments except
      # if the existing path is <tt>"/"</tt>. If the previous last segment
      # was empty (if the path had a trailing slash) the path after #extend
      # will contain two consecutive slashes. If that is undesired, call
      # #pop_if_empty first. To obtain a behavior similar to Url#join, call
      # #pop unconditionally first.
      #
      # So that parsing the serialization of a URL gives the same URL, a
      # segment is ignored if it is <tt>"."</tt> or <tt>".."</tt>. No
      # segments leave the path as it was. Each segment is read as #push
      # reads one, and a segment that raises leaves the URL as it was.
      # +segments+ that does not answer +each+ (+nil+, a String, or an
      # Integer) raises TypeError
      # ({Exceptions}[rdoc-ref:Ferro::Url@Exceptions]) before the URL is
      # touched. Mirrors the crate's <tt>PathSegmentsMut::extend</tt>
      # ({src/path_segments.rs:175-266}[https://docs.rs/crate/url/2.5.9/source/src/path_segments.rs#175-266]).
      #
      # [segments] Enumerable of Strings.
      #
      # === Example
      #
      #   url = Ferro::Url::Url.parse("https://github.com/")
      #   url.path_segments_mut.extend(["servo", "rust-url", "issues", "188"])
      #   url.as_str # => "https://github.com/servo/rust-url/issues/188"
      #
      #   url = Ferro::Url::Url.parse("https://github.com/servo")
      #   url.path_segments_mut.extend(["..", "rust-url", ".", "pulls"])
      #   url.as_str # => "https://github.com/servo/rust-url/pulls"
      def extend(segments)
        run([:extend, Arguments.enumerated(segments, "segments")])
      end

      # The URL as the Rust value holds it, with what follows the path cut
      # away, and the offsets it keeps, as the crate's +Debug+ text has
      # them: what Rust's <tt>{:?}</tt> formatting prints, formatted by
      # Rust. +inspect+ stays Ruby's. The text is that of a real
      # PathSegmentsMut made when this one was, with this one's calls run
      # on it, so it is what the long-lived Rust value would show. Each
      # call is recorded with a frozen copy of its segments, so changing a
      # String or Array after passing it does not change this text.
      #
      # Over a URL with a query or a fragment, the text is wrong or
      # missing. The crate's +Debug+ for this value reads offsets the value
      # has cut away: the cut keeps where the query and fragment started,
      # and +Url+'s +Debug+ slices the shorter text there for the path, the
      # query, and the fragment, in that order. Where a slice falls outside
      # the text, the crate panics (stops with an error Rust code cannot
      # catch as a value), so this raises ArgumentError first with Rust's
      # text for that slice, such as <tt>start byte index 22 is out of
      # bounds for string of length 21</tt>. Where every slice falls
      # inside, as after a call that lengthens the path, the crate shows
      # bytes from the wrong place, and so does this. Mirrors the crate's <tt>#[derive(Debug)]</tt> on
      # +PathSegmentsMut+ ({src/path_segments.rs:41-47}[https://docs.rs/crate/url/2.5.9/source/src/path_segments.rs#41-47]) and
      # +Url+'s +Debug+ ({src/lib.rs:2808-2825}[https://docs.rs/crate/url/2.5.9/source/src/lib.rs#2808-2825]).
      #
      # === Example
      #
      #   Ferro::Url::Url.parse("https://example.com/a").path_segments_mut { |path| path.push("b").debug }
      #   # => "PathSegmentsMut { url: Url { scheme: \"https\", cannot_be_a_base: false, username: \"\", password: None, host: Some(Domain(\"example.com\")), port: None, path: \"/a/b\", query: None, fragment: None }, after_first_slash: 20, after_path: \"\", old_after_path_position: 21 }"
      #
      #   Ferro::Url::Url.parse("https://example.com/a?b").path_segments_mut(&:debug)
      #   # raises ArgumentError, "start byte index 22 is out of bounds for string of length 21"
      def debug
        open!
        Native.path_segments_mut_debug(@start, @operations)
      end

      # Runs one operation on the URL's path, records a frozen copy of it
      # for #debug, and returns +self+.
      private def run(operation)
        open!
        @url.__send__(:writable!)
        Native.url_path_segments_mut(Arguments.native(@url), operation)
        @operations << record(operation)
        self
      end

      # A frozen copy of +operation+, which the crate has just taken, so a caller
      # who changes a segment String or Array afterwards cannot change
      # #debug.
      private def record(operation)
        operation.map do |part|
          case part
          when Symbol then part
          when String then part.dup.freeze
          else part.map { |segment| String(segment).dup.freeze }.freeze
          end
        end.freeze
      end

      # Ends this value's scope, as Rust's +Drop+ does at the end of
      # Url#path_segments_mut's block.
      private def drop
        @dropped = true
      end

      # Refuses a call once this value is dropped.
      private def open!
        raise IOError, "PathSegmentsMut dropped at the end of Url#path_segments_mut's block" if @dropped
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
