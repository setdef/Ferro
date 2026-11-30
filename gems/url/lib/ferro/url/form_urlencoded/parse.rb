# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

module Ferro
  module Url
    module FormUrlencoded
      #--
      # SPDX-SnippetBegin
      # SPDX-License-Identifier: MIT OR Apache-2.0
      # SPDX-SnippetCopyrightText: 2013-2016 The rust-url developers
      # SPDX-SnippetComment: Parse and its docs from form_urlencoded 1.2.3
      #   src/lib.rs:31-115
      #++

      # The return type of FormUrlencoded.parse and Url#query_pairs: an
      # iterator of <tt>[name, value]</tt> pairs, percent-decoded.
      #
      # A form body or a query string can be long, and a program often
      # needs only the first pair that matches. An Array would decode every
      # pair first; this decodes one pair each time you ask.
      #
      # #next answers the next pair, or +nil+ at the end. #each yields the
      # pairs that remain and leaves the iterator at the end, so it includes
      # +Enumerable+: <tt>to_a</tt>, +find+, and the rest read from where
      # the iterator is. +dup+ copies it where it stands, and the copy goes
      # on alone. It reads a copy of the input taken when it was made, so a
      # later change to the String or the Url it came from does not reach
      # it. #into_owned answers an Enumerator of the pairs that remain.
      #
      # Each call to #next decodes one pair, in time in proportion to its
      # length, with Ruby's global VM lock held, and makes two new Strings.
      # A +dup+ shares the copied input, so it costs the same whatever the
      # input's length. +to_a+ decodes every pair that remains and keeps
      # them all, so on a long form body prefer +find+, +first+, or #next
      # when you need only some of the pairs.
      #
      # The iterator of the
      # {form_urlencoded crate}[rdoc-ref:Ferro::Url::FormUrlencoded] answers
      # +None+ (Rust's +nil+) at the end, as #next answers +nil+. Its type is +Copy+, which in Rust means a value copied bit
      # for bit wherever it is passed, so a Rust copy also goes on alone.
      #
      # Mirrors the crate's +Parse+ ({src/lib.rs:42-115}[https://docs.rs/crate/form_urlencoded/1.2.3/source/src/lib.rs#42-115]).
      #
      # === Example
      #
      #   pairs = Ferro::Url::FormUrlencoded.parse("a=1&b=2")
      #   pairs.next # => ["a", "1"]
      #   pairs.to_a # => [["b", "2"]]
      #   pairs.next # => nil
      class Parse
        include Enumerable

        private_class_method :new

        # Holds +native+, the crate's iterator.
        #
        # [native] The native Parse.
        def initialize(native)
          @native = native
        end

        # The next <tt>[name, value]</tt> pair, or +nil+ when there are no
        # more. Mirrors +Parse+'s +Iterator::next+
        # ({src/lib.rs:48-68}[https://docs.rs/crate/form_urlencoded/1.2.3/source/src/lib.rs#48-68]).
        #
        # === Example
        #
        #   pairs = Ferro::Url::FormUrlencoded.parse("a=1")
        #   pairs.next # => ["a", "1"]
        #   pairs.next # => nil
        def next
          Native.parse_next(@native)
        end

        # Yields each pair that remains, then leaves the iterator at the
        # end. Without a block, returns an Enumerator. Rust's
        # <tt>for pair in pairs.by_ref()</tt> loop, which leaves the
        # iterator usable afterwards, does the same.
        #
        # === Example
        #
        #   Ferro::Url::FormUrlencoded.parse("a=1&b=2").each { |name, value| puts "#{name}: #{value}" }
        def each
          return enum_for(:each) unless block_given?

          while (pair = self.next)
            yield pair
          end
          self
        end

        # An Enumerator of the pairs that remain, the same pairs #each
        # yields. This Parse keeps its place: the Enumerator reads a copy of
        # it, as +dup+ makes, and is at the end once it has been read. At
        # the end, Enumerator#next raises +StopIteration+ where #next
        # answers +nil+.
        #
        # In Rust, +into_owned+ answers a +ParseIntoOwned+, which yields
        # pairs of +String+ instead of pairs of <tt>Cow<str></tt> (a string
        # that may point into the input instead of copying it). A Ruby pair
        # is always two Strings of the caller's, so the Enumerator is what
        # +ParseIntoOwned+ is, an iterator over the same pairs. The crate's
        # +into_owned+ takes a +Copy+ value, so the Rust caller's iterator
        # keeps its place too. Mirrors the crate's <tt>Parse::into_owned</tt> and
        # +ParseIntoOwned+ ({src/lib.rs:95-115}[https://docs.rs/crate/form_urlencoded/1.2.3/source/src/lib.rs#95-115]).
        #
        # === Example
        #
        #   pairs = Ferro::Url::FormUrlencoded.parse("a=1&b=2")
        #   pairs.next # => ["a", "1"]
        #   pairs.into_owned.to_a # => [["b", "2"]]
        #   pairs.next # => ["b", "2"]
        def into_owned
          dup.each
        end

        # +dup+ and +clone+ copy the iterator where it stands, as Rust's
        # +Copy+ does.
        private def initialize_copy(source)
          super
          @native = Native.parse_copy(source.__send__(:native))
        end

        # The native Parse, for the native layer.
        private attr_reader :native
      end

      #--
      # SPDX-SnippetEnd
      #++
    end
  end
end
