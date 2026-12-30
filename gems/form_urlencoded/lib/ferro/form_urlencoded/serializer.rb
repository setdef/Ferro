# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

module Ferro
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
          # A target that writes the pairs itself keeps its own start.
          start_position = Arguments.writes?(target) ? nil : Native.form_suffix_start(Arguments.target_string(target), start_position)
          serializer = allocate
          serializer.__send__(:initialize, target, start_position)
          serializer
        end
      end

      def initialize(target, start_position)
        @target = target
        @start_position = start_position
        @encoding = nil
        @finished = false
        @dropped = nil
        @no_clone = Native.no_clone
        # Each of the crate's methods takes &mut self, so a call holds this
        # while it runs.
        @loan = Thread::Mutex.new
      end

      def clear
        run(:clear) { [] }
      end

      def encoding_override(new)
        lend do
          open!
          raise TypeError, "#{Arguments.class_of(new)} does not respond to call" unless nil.equal?(new) || Arguments.responds?(new, :call)

          @encoding = new
        end
        self
      end

      def append_pair(name, value)
        run(:append_pair) { [name, value] }
      end

      def append_key_only(name)
        run(:append_key_only) { [name] }
      end

      def extend_pairs(iter)
        run(:extend_pairs) { Arguments.pairs(iter, "iter").flatten(1) }
      end

      def extend_keys_only(iter)
        run(:extend_keys_only) { Arguments.as_ref_strs(iter, "iter") }
      end

      def finish
        # The target's finish runs after the loan: the crate takes the target
        # out before it calls it.
        target = lend do
          open!
          raise IOError, "url::form_urlencoded::Serializer double finish" if @finished

          @finished = true
          @target
        end
        case target
        when String then _ = target
        else (_ = target).__send__(:finish)
        end
      end

      private def drop(scope)
        @dropped = scope
      end

      private def initialize_copy(_source)
        raise TypeError, "can't copy #{self.class}: form_urlencoded's Serializer is not Clone"
      end

      private def open!
        raise IOError, "url::form_urlencoded::Serializer dropped at the end of #{@dropped}" if @dropped
      end

      private def lend
        # A call from the code this one runs raises, where Rust does not
        # compile it, and another thread waits, as for a Mutex around the
        # crate's serializer. A trap handler cannot wait, so a free
        # serializer is taken without waiting.
        Arguments.writable!(self)
        raise "can't call a Serializer while another of its calls runs" if @loan.owned?

        begin
          @loan.lock unless @loan.try_lock
          yield
        ensure
          @loan.unlock if @loan.owned?
        end
      end

      private def run(name)
        lend do
          open!
          raise IOError, "url::form_urlencoded::Serializer finished" if @finished

          texts = yield
          texts = texts.map { |text| Native.text(text) } if @encoding
          operation = operation(name, texts)
          target = @target
          if Arguments.writes?(target)
            (_ = target).__send__(:form_urlencoded_serialize, operation, encode(texts))
          else
            string = Arguments.target_string(_ = target)
            write(string, operation, encode(texts))
          end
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

        texts.map { |text| [text, Arguments.encoded(Kernel.instance_method(:method).bind_call(encoding, :call).call(text))] }
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
