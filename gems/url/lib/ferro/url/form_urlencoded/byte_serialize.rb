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
          @bytes = Native.bytes(input).freeze
          @native = Native.form_byte_serialize(@bytes)
          @peeked = nil
          # A lambda rather than a block: Steep fails on a block given to
          # super, as ferro-global-hotkey's IterNames says.
          super(&-> (slices) { walk(slices) })
        end

        def next
          slice = peek
          @peeked = nil
          slice
        end

        def peek
          @peeked ||= Native.byte_serialize_next(@native)
          @peeked || raise(StopIteration, "iteration reached an end")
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
