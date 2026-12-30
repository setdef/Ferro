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
    # SPDX-SnippetComment: ByteSerialize and its docs from form_urlencoded
    #   1.2.3 src/lib.rs:117-172
    #++

    class ByteSerialize < Enumerator
      private_class_method :new

      def initialize(input) # :nodoc:
        # Ruby 4.0 on Windows, where a C long is 32 bits, raises
        # ArgumentError in String#freeze of a String of 2**31 - 1 bytes, its
        # longest, since it resizes the buffer. Kernel#freeze does not.
        @bytes = Kernel.instance_method(:freeze).bind_call(Native.bytes(input))
        @native = Native.form_byte_serialize(@bytes)
        @peeked = nil
        # A lambda rather than a block: Steep fails on a block given to
        # super, as ferro-global_hotkey's IterNames says.
        super(&-> (slices) { walk(slices) })
      end

      def next
        advance || raise(StopIteration, "iteration reached an end")
      end

      def peek
        peeked = @peeked
        # The position, the upper bound of size_hint, is asked alone, since
        # asking for the slice copies it.
        return peeked[1] if peeked && peeked[0] == Native.byte_serialize_size_hint(@native).last

        position, slice = Native.byte_serialize_peek(@native)
        Arguments.writable!(self)
        raise StopIteration, "iteration reached an end" unless position && slice

        @peeked = [position, slice]
        slice
      end

      def next_values
        [self.next]
      end

      def peek_values
        [peek]
      end

      def rewind
        @native = Native.form_byte_serialize(@bytes)
        @peeked = nil
        self
      end

      def size_hint
        Native.byte_serialize_size_hint(@native)
      end

      def debug
        Native.byte_serialize_debug(@native)
      end

      private def walk(slices)
        while (slice = advance)
          slices << slice
        end
      end

      private def advance
        # Asked before each item, since a walk's block may freeze the iterator.
        Arguments.writable!(self)
        position, slice = Native.byte_serialize_next(@native)
        peeked = @peeked
        # The slice #peek answered is returned as the same object.
        (peeked && peeked[0] == position) ? peeked[1] : slice
      end

      private def initialize_copy(_source)
        raise TypeError, "can't copy #{self.class}: form_urlencoded's ByteSerialize is not Clone"
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
