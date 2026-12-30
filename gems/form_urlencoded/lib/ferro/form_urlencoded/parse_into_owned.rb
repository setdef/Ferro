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
    # SPDX-SnippetComment: ParseIntoOwned and its docs from form_urlencoded
    #   1.2.3 src/lib.rs:101-115
    #++

    class ParseIntoOwned < Enumerator
      private_class_method :new

      def initialize(native) # :nodoc:
        @start = native
        @native = Native.parse_copy(native)
        @peeked = nil
        # A lambda rather than a block: Steep fails on a block given to
        # super, as ferro-global_hotkey's IterNames says.
        super(&-> (pairs) { walk(pairs) })
      end

      def next
        Arguments.writable!(self)
        pair = peek
        @peeked = nil
        pair
      end

      def peek
        peeked = @peeked
        return peeked if peeked

        Arguments.writable!(self)
        @peeked = Native.parse_next(@native)
        @peeked || raise(StopIteration, "iteration reached an end")
      end

      def next_values
        [self.next]
      end

      def peek_values
        [peek]
      end

      def rewind
        @native = Native.parse_copy(@start)
        @peeked = nil
        self
      end

      private def walk(pairs)
        Arguments.writable!(self)
        while (pair = @peeked || Native.parse_next(@native))
          @peeked = nil
          pairs << pair
          # The block may have frozen the iterator, which then stays put.
          Arguments.writable!(self)
        end
      end

      private def initialize_copy(_source)
        raise TypeError, "can't copy #{self.class}: form_urlencoded's ParseIntoOwned is not Clone"
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
