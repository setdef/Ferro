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
      # SPDX-SnippetComment: Serializer, its methods, their docs, and its
      #   panic messages from form_urlencoded 1.2.3 src/lib.rs:174-358
      #++

      # The <tt>application/x-www-form-urlencoded</tt> serializer
      # (https://url.spec.whatwg.org/#concept-urlencoded-serializer).
      #
      # A form or a query string is a list of pairs joined by <tt>&</tt>,
      # each encoded by rules that are easy to get almost right. The
      # serializer appends pairs to a target, separating and encoding them
      # as the URL Standard says.
      #
      # The target is a String, which the serializer changes in place, or
      # the URL's query, for a serializer from Url#query_pairs_mut. Each
      # method returns +self+ until #finish returns the target: the String,
      # or the Url. #finish uses the serializer up: any later call raises
      # +IOError+, as a closed IO does. One that Url#query_pairs_mut gave a
      # block is spent when the block ends, and raises +IOError+ the same
      # way.
      #
      # In Rust the target is a <tt>&mut String</tt>, a reference through
      # which the serializer changes the caller's String. After #finish the
      # {form_urlencoded crate}[rdoc-ref:Ferro::Url::FormUrlencoded] panics
      # (stops with an error Rust code cannot catch as a value), and the
      # +IOError+ carries the panic's message. A serializer from
      # Url#query_pairs_mut borrows the URL, which means no other code may
      # use the URL until the serializer is dropped (goes out of scope); the
      # block's end stands for the drop.
      #
      # Each call appends to a String target in place, as the crate does,
      # so its cost grows with what it writes, not with the target's
      # length, and many #append_pair calls cost what one #extend_pairs
      # of the same pairs does, plus the calls. A String target that is
      # not valid UTF-8 text is converted by the first call that writes,
      # which copies it once and raises EncodingError for bytes that are
      # not text. A serializer from Url#query_pairs_mut changes the URL in
      # place instead. The String target ends up in UTF-8 whatever its
      # encoding was.
      #
      # Mirrors the crate's +Serializer+ ({src/lib.rs:174-345}[https://docs.rs/crate/form_urlencoded/1.2.3/source/src/lib.rs#174-345]).
      #
      # === Example
      #
      #   encoded = Ferro::Url::FormUrlencoded::Serializer.new(+"")
      #     .append_pair("foo", "bar & baz")
      #     .append_pair("saison", "Été+hiver")
      #     .finish
      #   encoded # => "foo=bar+%26+baz&saison=%C3%89t%C3%A9%2Bhiver"
      class Serializer
        class << self
          # Creates a new <tt>application/x-www-form-urlencoded</tt>
          # serializer for the given target.
          #
          # If the target is non-empty, its content is assumed to already be
          # in <tt>application/x-www-form-urlencoded</tt> syntax, and the
          # first pair follows it after a <tt>&</tt>. The serializer changes
          # the target in place, so it must not be frozen: the first call
          # that writes to a frozen String raises FrozenError
          # ({Exceptions}[rdoc-ref:Ferro::Url@Exceptions]). A String literal
          # is frozen in a file with <tt># frozen_string_literal: true</tt>,
          # so start from <tt>+""</tt> or <tt>String.new</tt>. An object
          # that answers +to_str+ is read through it, as any text argument
          # is, and the serializer changes the String +to_str+ answered:
          # #finish returns that String. Anything else, +nil+ included,
          # raises TypeError ({Exceptions}[rdoc-ref:Ferro::Url@Exceptions]).
          # Mirrors the crate's <tt>Serializer::new</tt>
          # ({src/lib.rs:209-215}[https://docs.rs/crate/form_urlencoded/1.2.3/source/src/lib.rs#209-215]).
          #
          # [target] String, or an object with +to_str+, which the
          #          serializer appends to.
          #
          # === Examples
          #
          #   Ferro::Url::FormUrlencoded::Serializer.new(+"a=1").append_pair("b", "2").finish # => "a=1&b=2"
          #
          #   # Wrong: a frozen literal cannot be changed in place.
          #   Ferro::Url::FormUrlencoded::Serializer.new("".freeze).append_pair("a", "1")
          #   # raises FrozenError, "can't modify frozen String: \"\""
          def new(target)
            for_suffix(target, 0)
          end

          # Creates a new <tt>application/x-www-form-urlencoded</tt>
          # serializer for a suffix of the given target, starting at byte
          # +start_position+.
          #
          # If that suffix is non-empty, its content is assumed to already be
          # in <tt>application/x-www-form-urlencoded</tt> syntax. If
          # +start_position+ exceeds the target's length, it is set to the
          # target's length. The serializer keeps that start for its life,
          # even if you change the String's length afterwards. A start
          # inside a character is accepted here and refused by #clear. The
          # target must not be frozen, as for Serializer.new. A negative or
          # too large Integer raises RangeError, and anything but an
          # Integer raises TypeError, as does a target that is not a String
          # or an object with +to_str+, which is read as Serializer.new
          # reads it
          # ({Exceptions}[rdoc-ref:Ferro::Url@Exceptions]). Mirrors the
          # crate's <tt>Serializer::for_suffix</tt>
          # ({src/lib.rs:217-231}[https://docs.rs/crate/form_urlencoded/1.2.3/source/src/lib.rs#217-231]).
          #
          # [target] String, or an object with +to_str+, which the
          #          serializer appends to.
          # [start_position] Integer, the byte where the pairs start.
          #
          # === Examples
          #
          #   Ferro::Url::FormUrlencoded::Serializer.for_suffix(+"/search?", 8).append_pair("q", "ruby").finish
          #   # => "/search?q=ruby"
          #   Ferro::Url::FormUrlencoded::Serializer.for_suffix(+"/search?lang=en", 8).append_pair("q", "ruby").finish
          #   # => "/search?lang=en&q=ruby"
          #   Ferro::Url::FormUrlencoded::Serializer.for_suffix(+"?", 5).append_pair("q", "1").finish # => "?q=1"
          #   Ferro::Url::FormUrlencoded::Serializer.for_suffix(+"?", -1)
          #   # raises RangeError, "can't convert negative integer to unsigned"
          def for_suffix(target, start_position)
            string = String.try_convert(target)
            raise TypeError, "no implicit conversion of #{target.class} into String" unless string

            target = string
            serializer = allocate
            serializer.__send__(:initialize, target, Native.form_suffix_start(target, start_position))
            serializer
          end

          # A serializer over a URL's query, for Url#query_pairs_mut.
          private def over_url_query(query)
            serializer = allocate
            serializer.__send__(:initialize, query, nil)
            serializer
          end
        end

        # Holds the target, the start of its suffix (+nil+ for a UrlQuery,
        # whose start is the URL's query), no encoding override, and neither
        # finished nor dropped.
        #
        # [target] String or UrlQuery.
        # [start_position] Integer, or +nil+ for a UrlQuery.
        def initialize(target, start_position)
          @target = target
          @start_position = start_position
          @encoding = nil
          @finished = false
          @dropped = false
        end

        # Removes any existing name/value pair: everything in a String
        # target from the start position on, and leaves what comes before.
        # Raises +IOError+ if called after #finish, and FrozenError for a
        # frozen String target. A start position inside a character of a
        # String target raises +ArgumentError+, with the message of the
        # panic Rust's standard library raises when the crate cuts the
        # String there ({Exceptions}[rdoc-ref:Ferro::Url@Exceptions]). The
        # crate accepts such a start until +clear+ cuts there.
        # Mirrors the crate's <tt>Serializer::clear</tt>
        # ({src/lib.rs:233-239}[https://docs.rs/crate/form_urlencoded/1.2.3/source/src/lib.rs#233-239]).
        #
        # === Example
        #
        #   Ferro::Url::FormUrlencoded::Serializer.new(+"a=1").clear.append_pair("b", "2").finish # => "b=2"
        #   Ferro::Url::FormUrlencoded::Serializer.for_suffix(+"/search?lang=en", 8).clear.finish # => "/search?"
        #
        #   Ferro::Url::FormUrlencoded::Serializer.for_suffix(+"é", 1).clear
        #   # raises ArgumentError, "assertion failed: self.is_char_boundary(new_len)"
        def clear
          run([:clear], [])
        end

        # Sets the character encoding to be used for names and values before
        # percent-encoding.
        #
        # +new+ is any object that responds to +call+: it takes each name and
        # value as a String and returns the String whose bytes are encoded.
        # The serializer calls it for every name and value of an operation,
        # in the order the crate encodes them, before the crate runs; an
        # exception it raises stops the operation with nothing written, and
        # leaves the override set. A return value that is not a String
        # raises TypeError the same way, and anything but +nil+ or an object
        # that answers +call+ raises TypeError here
        # ({Exceptions}[rdoc-ref:Ferro::Url@Exceptions]). It does not touch
        # the target, so it works after #finish, as it does in Rust.
        # Mirrors the crate's <tt>Serializer::encoding_override</tt>
        # ({src/lib.rs:241-245}[https://docs.rs/crate/form_urlencoded/1.2.3/source/src/lib.rs#241-245]).
        #
        # [new] Callable from a String to a String, or +nil+ for UTF-8.
        #
        # === Example
        #
        #   latin1 = ->(text) { text.encode("ISO-8859-1").b }
        #   Ferro::Url::FormUrlencoded::Serializer.new(+"").encoding_override(latin1)
        #     .append_pair("q", "é").finish # => "q=%E9"
        #
        #   # A character the encoding lacks raises; replace it to go on.
        #   replacing = ->(text) { text.encode("ISO-8859-1", undef: :replace).b }
        #   Ferro::Url::FormUrlencoded::Serializer.new(+"").encoding_override(replacing)
        #     .append_pair("q", "€").finish # => "q=%3F"
        def encoding_override(new)
          open!
          raise TypeError, "#{new.class} does not respond to call" unless new.nil? || new.respond_to?(:call)

          @encoding = new
          self
        end

        # Serializes and appends a name/value pair, after a <tt>&</tt> when
        # pairs come before it. An empty value writes <tt>a=</tt>, and an
        # empty name and value write <tt>=</tt>. Mirrors the crate's
        # <tt>Serializer::append_pair</tt>
        # ({src/lib.rs:247-259}[https://docs.rs/crate/form_urlencoded/1.2.3/source/src/lib.rs#247-259]).
        #
        # Each name and value is read as UTF-8 text: a String in another
        # encoding is converted to UTF-8 first, so an ISO-8859-1
        # <tt>"é"</tt> is written <tt>%C3%A9</tt>, as a UTF-8 one is; use
        # #encoding_override to write other bytes. +nil+, a Symbol, or an
        # Integer raises TypeError, and invalid bytes, or a binary String
        # with a byte over 127, raise EncodingError, before anything is
        # written. A frozen String target raises FrozenError, and a call
        # after #finish raises IOError
        # ({Exceptions}[rdoc-ref:Ferro::Url@Exceptions]).
        #
        # [name] String.
        # [value] String.
        #
        # === Examples
        #
        #   Ferro::Url::FormUrlencoded::Serializer.new(+"").append_pair("a", "b c").finish # => "a=b+c"
        #   Ferro::Url::FormUrlencoded::Serializer.new(+"").append_pair("a", "").finish # => "a="
        #   Ferro::Url::FormUrlencoded::Serializer.new(+"").append_pair("a", nil)
        #   # raises TypeError, "no implicit conversion of nil into String"
        def append_pair(name, value)
          run([:append_pair, name, value], [name, value])
        end

        # Serializes and appends a name of parameter without any value, and
        # without <tt>=</tt>. An empty name writes nothing but the
        # <tt>&</tt> that separates it from pairs before it. Mirrors the
        # crate's <tt>Serializer::append_key_only</tt>
        # ({src/lib.rs:261-272}[https://docs.rs/crate/form_urlencoded/1.2.3/source/src/lib.rs#261-272]).
        #
        # The name is read as UTF-8 text: a String in another
        # encoding is converted to UTF-8 first, so an ISO-8859-1
        # <tt>"é"</tt> is written <tt>%C3%A9</tt>, as a UTF-8 one is; use
        # #encoding_override to write other bytes. +nil+, a Symbol, or an
        # Integer raises TypeError, and invalid bytes, or a binary String
        # with a byte over 127, raise EncodingError, before anything is
        # written. A frozen String target raises FrozenError, and a call
        # after #finish raises IOError
        # ({Exceptions}[rdoc-ref:Ferro::Url@Exceptions]).
        #
        # [name] String.
        #
        # === Examples
        #
        #   Ferro::Url::FormUrlencoded::Serializer.new(+"").append_key_only("flag").finish # => "flag"
        #   Ferro::Url::FormUrlencoded::Serializer.new(+"a=1").append_key_only("").finish # => "a=1&"
        def append_key_only(name)
          run([:append_key_only, name], [name])
        end

        # Serializes and appends a number of name/value pairs, in order, as
        # #append_pair does for each, in one call. A
        # name that comes twice is written twice, and no pairs write
        # nothing. Raises +IOError+ if called after #finish, FrozenError
        # for a frozen String target, and TypeError, before anything is
        # written, if +iter+ does not answer +each+ (+nil+, a String, or an
        # Integer)
        # ({Exceptions}[rdoc-ref:Ferro::Url@Exceptions]). Mirrors the crate's
        # <tt>Serializer::extend_pairs</tt> ({src/lib.rs:274-302}[https://docs.rs/crate/form_urlencoded/1.2.3/source/src/lib.rs#274-302]).
        #
        # [iter] Enumerable of name and value pairs, such as a Hash.
        #
        # === Example
        #
        #   Ferro::Url::FormUrlencoded::Serializer.new(+"").extend_pairs({ "a" => "1", "b" => "2" }).finish # => "a=1&b=2"
        #   Ferro::Url::FormUrlencoded::Serializer.new(+"").extend_pairs([["a", "1"], ["a", "2"]]).finish # => "a=1&a=2"
        def extend_pairs(iter)
          pairs = Arguments.pairs(iter, "iter")
          run([:extend_pairs, pairs], pairs.flatten(1))
        end

        # Serializes and appends a number of names without values, in order,
        # as #append_key_only does for each, in one call. Raises +IOError+ if called after #finish, FrozenError for
        # a frozen String target, and TypeError, before anything is
        # written, if +iter+ does not answer +each+ (+nil+, a String, or an
        # Integer)
        # ({Exceptions}[rdoc-ref:Ferro::Url@Exceptions]). Mirrors the crate's
        # <tt>Serializer::extend_keys_only</tt> ({src/lib.rs:304-325}[https://docs.rs/crate/form_urlencoded/1.2.3/source/src/lib.rs#304-325]).
        #
        # [iter] Enumerable of Strings.
        #
        # === Example
        #
        #   Ferro::Url::FormUrlencoded::Serializer.new(+"").extend_keys_only(["a", "b"]).finish # => "a&b"
        def extend_keys_only(iter)
          names = Arguments.enumerated(iter, "iter")
          run([:extend_keys_only, names], names)
        end

        # Returns the target: the String, the same object you passed, or the
        # Url for a serializer from Url#query_pairs_mut. Every later call to
        # this serializer raises +IOError+, a second #finish included, where
        # the crate panics; so does a call to one from Url#query_pairs_mut's
        # block after the block ends
        # ({Exceptions}[rdoc-ref:Ferro::Url@Exceptions]). Mirrors the crate's
        # <tt>Serializer::finish</tt> ({src/lib.rs:327-345}[https://docs.rs/crate/form_urlencoded/1.2.3/source/src/lib.rs#327-345]).
        #
        # === Example
        #
        #   Ferro::Url::FormUrlencoded::Serializer.new(+"").append_pair("a", "1").finish # => "a=1"
        #
        #   serializer = Ferro::Url::FormUrlencoded::Serializer.new(+"")
        #   serializer.finish # => ""
        #   serializer.finish # raises IOError, "url::form_urlencoded::Serializer double finish"
        def finish
          open!
          raise IOError, "url::form_urlencoded::Serializer double finish" if @finished

          @finished = true
          target = @target
          target.is_a?(UrlQuery) ? target.__send__(:url) : target
        end

        # Ends this serializer's scope, as Rust drops it at the end of
        # Url#query_pairs_mut's block.
        private def drop
          @dropped = true
        end

        # Refuses a call once this serializer is dropped.
        private def open!
          raise IOError, "url::form_urlencoded::Serializer dropped at the end of Url#query_pairs_mut's block" if @dropped
        end

        # Runs one operation on the target, with the encodings of +texts+
        # computed first, and returns +self+.
        private def run(operation, texts)
          open!
          raise IOError, "url::form_urlencoded::Serializer finished" if @finished

          encodings = encode(texts)
          target = @target
          if target.is_a?(UrlQuery)
            url = target.__send__(:url)
            url.__send__(:writable!)
            Native.url_query_pairs_mut(Arguments.native(url), operation, encodings)
          else
            write(target, operation, encodings)
          end
          self
        end

        # Applies +operation+ to the String +target+. A String that is
        # valid UTF-8 is changed in place: an append adds the text
        # form_urlencoded pushes, as its own +push_str+ does, and +clear+
        # cuts the target at the start. Any other String is converted to
        # UTF-8 by one pass through the native layer, which is how it ends
        # up in UTF-8 whatever it was (and raises EncodingError for bytes
        # that are not text); the calls after that are in place.
        private def write(target, operation, encodings)
          start_position = @start_position || 0
          return target.replace(Native.form_serialize(target, start_position, operation, encodings)) unless target.encoding == Encoding::UTF_8 && target.valid_encoding?

          start_position = [start_position, target.bytesize].min
          if operation.first == :clear
            truncate(target, start_position)
          else
            target << Native.form_serialize_tail(target.bytesize > start_position, operation, encodings)
          end
        end

        # Cuts +target+ at byte +start_position+, as Rust's
        # <tt>String::truncate</tt> does, which panics inside a character
        # (form_urlencoded 1.2.3 src/lib.rs:233-239); the panic's message
        # goes to ArgumentError, as the error rule has it.
        private def truncate(target, start_position)
          target.bytesplice(start_position, target.bytesize - start_position, "")
        rescue IndexError
          raise ArgumentError, "assertion failed: self.is_char_boundary(new_len)"
        end

        # <tt>[[text, bytes], ...]</tt> for each of +texts+ through the
        # encoding override, or +nil+ without one.
        private def encode(texts)
          encoding = @encoding
          return unless encoding

          texts.map { |text| [text, Arguments.encoded(encoding.method(:call).call(text))] }
        end
      end

      #--
      # SPDX-SnippetEnd
      #++
    end
  end
end
