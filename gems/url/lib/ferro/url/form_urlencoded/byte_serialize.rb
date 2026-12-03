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
          slice = @peeked || Native.byte_serialize_next(@native) || raise(StopIteration, "iteration reached an end")
          @peeked = nil
          slice
        end

        def peek
          peeked = @peeked
          return peeked if peeked

          rest = Native.byte_serialize_size_hint(@native).last || 0
          slice = Native.byte_serialize_next(@native) || raise(StopIteration, "iteration reached an end")
          @unpeeked_from = @bytes.bytesize - rest
          @peeked = slice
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
          Native.byte_serialize_size_hint(unpeeked)
        end

        def debug
          Native.byte_serialize_debug(unpeeked)
        end

        private def unpeeked
          return @native unless @peeked

          # Ruby's peek leaves the slice it took to come, so the iterator as
          # it stood is a ByteSerialize over the bytes from there on. The
          # upper bound of form_urlencoded's size_hint is the length of the
          # bytes left (src/lib.rs:165-171), which #peek read before it took
          # the slice.

          # String#byteslice of the whole of a String of 2**31 - 1 bytes, its
          # longest on Ruby 4.0 on Windows, ends the process, and the whole
          # of the bytes is the rest from the start.
          return Native.form_byte_serialize(@bytes) if @unpeeked_from.zero?

          Native.form_byte_serialize((@bytes.byteslice(@unpeeked_from..) || "").freeze)
        end

        private def walk(slices)
          while (slice = @peeked || Native.byte_serialize_next(@native))
            @peeked = nil
            slices << slice
          end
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
end
