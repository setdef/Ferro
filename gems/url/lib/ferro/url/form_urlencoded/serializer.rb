# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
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

      class Serializer
        class << self
          def new(target)
            for_suffix(_ = target, 0)
          end

          def for_suffix(target, start_position)
            target = String.try_convert(target) || Arguments.target(_ = target)
            serializer = allocate
            serializer.__send__(:initialize, target, Native.form_suffix_start(Arguments.target_string(target), start_position))
            serializer
          end

          private def over_url_query(query)
            serializer = allocate
            serializer.__send__(:initialize, query, nil)
            serializer
          end
        end

        def initialize(target, start_position)
          @target = target
          @start_position = start_position
          @encoding = nil
          @finished = false
          @dropped = false
          @no_clone = Native.no_clone
        end

        def clear
          run(:clear, [])
        end

        def encoding_override(new)
          open!
          raise TypeError, "#{new.class} does not respond to call" unless new.nil? || new.respond_to?(:call)

          @encoding = new
          self
        end

        def append_pair(name, value)
          run(:append_pair, [name, value])
        end

        def append_key_only(name)
          run(:append_key_only, [name])
        end

        def extend_pairs(iter)
          run(:extend_pairs, Arguments.pairs(iter, "iter").flatten(1))
        end

        def extend_keys_only(iter)
          run(:extend_keys_only, Arguments.as_ref_strs(iter, "iter"))
        end

        def finish
          open!
          raise IOError, "url::form_urlencoded::Serializer double finish" if @finished

          @finished = true
          case (target = @target)
          when UrlQuery then target.__send__(:url)
          when String then _ = target
          else target.finish
          end
        end

        private def drop
          @dropped = true
        end

        private def initialize_copy(_source)
          raise TypeError, "can't copy #{self.class}: form_urlencoded's Serializer is not Clone"
        end

        private def open!
          raise IOError, "url::form_urlencoded::Serializer dropped at the end of Url#query_pairs_mut's block" if @dropped
        end

        private def run(name, texts)
          open!
          raise IOError, "url::form_urlencoded::Serializer finished" if @finished

          texts = texts.map { |text| Native.text(text) } if @encoding
          operation = operation(name, texts)
          case (target = @target)
          when UrlQuery
            encodings = encode(texts)
            url = target.__send__(:url)
            url.__send__(:writable!)
            Native.url_query_pairs_mut(Arguments.native(url), operation, encodings)
          else
            string = Arguments.target_string(target)
            write(string, operation, encode(texts))
          end
          self
        end

        private def operation(name, texts)
          case name
          when :extend_pairs then [name, texts.each_slice(2).to_a]
          when :extend_keys_only then [name, texts]
          else [name, *texts]
          end
        end

        private def write(target, operation, encodings)
          start_position = @start_position || 0
          return write_converted(target, start_position, operation, encodings) unless target.encoding == Encoding::UTF_8 && target.valid_encoding?

          start_position = [start_position, target.bytesize].min
          if operation.first == :clear
            truncate(target, start_position)
          else
            tail = Native.form_serialize_tail(target.bytesize > start_position, operation, encodings)
            # Ruby 4.0 on Windows, where a C long is 32 bits, ends the process
            # in String#<< when the result would be 2**31 - 1 bytes, its
            # longest, for a target that another String shares, and for a short
            # one whether it is shared or not (setdef/Ferro#406), even when it
            # appends nothing to a shared one. A target with nothing to append
            # is only checked, as the check << makes is, for being frozen.
            tail.empty? ? target.replace(target) : append(target, tail)
          end
        end

        private def append(target, tail)
          # String#<<, after the check it makes of a String that shares
          # nothing: ArgumentError, with its message, where the result would
          # be longer than this Ruby's Strings. On a String that another
          # String shares, Ruby 4.0 on Windows ends the process before it
          # makes that check. A result of 2 ** 31 bytes or more is too long
          # only where lengths are 32 bits, which a request for a buffer of
          # 2 ** 62 bytes, more than any machine has, shows by raising
          # RangeError at once, where wider lengths raise NoMemoryError, and
          # neither allocates anything. (One of 2 ** 31 bytes answers the
          # same, but where lengths are wider it costs 2 GiB that the
          # process keeps until a garbage collection.)
          size = target.bytesize + tail.bytesize
          if size >= 2 ** 31
            begin
              String.new(capacity: 2 ** 62)
            rescue RangeError
              raise ArgumentError, "string sizes too big"
            rescue NoMemoryError
              nil
            end
          end

          (size == (2 ** 31) - 1) ? join(target, tail) : target << tail
        end

        private def join(target, tail)
          # Ruby 4.0 on Windows ends the process in String#<< when the result
          # is 2**31 - 1 bytes, its longest, for a target that another String
          # shares and for a short one (setdef/Ferro#406). String#+ makes that
          # String, and String#replace of a copy of it shares its bytes where
          # replace of the String itself copies them, as ferro-time does.
          target.replace((target + tail).dup)
        end

        private def write_converted(target, start_position, operation, encodings)
          # The prefix converts as the target does, so a start inside one of
          # its characters raises here, with the target unchanged.
          #
          # Ruby 4.0 on Windows, where a C long is 32 bits, ends the process
          # in String#replace of a String of 2**31 - 1 bytes, its longest,
          # that Rust made, and a String#dup of the answer, which shares its
          # bytes, is one replace takes. A prefix as long as the target is the
          # target, and a shorter one is sliced by the native layer, since
          # String#byteslice ends the process on any part of such a String.
          prefix = (start_position < target.bytesize) ? Arguments.slice(target, 0, start_position) : target
          start_position = Native.text(prefix).bytesize
          target.replace(Native.form_serialize(target, start_position, operation, encodings).dup)
          @start_position = start_position
        end

        private def truncate(target, start_position)
          # Ruby 4.0 on Windows, where a C long is 32 bits, ends the process
          # in String#bytesplice of a String of 2**31 - 1 bytes, its longest,
          # that another String shares. String#replace of the prefix cuts the
          # same bytes without it, and a cut inside a character leaves a
          # prefix that is not valid, as bytesplice's IndexError says.
          # Nothing to cut is only checked for being frozen.
          return target.replace(target) if start_position == target.bytesize

          prefix = Arguments.slice(target, 0, start_position)
          raise ArgumentError, "assertion failed: self.is_char_boundary(new_len)" unless prefix.valid_encoding?

          target.replace(prefix)
        end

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
