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
    # SPDX-SnippetComment: Parse and its docs from form_urlencoded 1.2.3
    #   src/lib.rs:31-115
    #++

    class Parse < Enumerator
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
        advance || raise(StopIteration, "iteration reached an end")
      end

      def peek
        peeked = @peeked
        # The position is asked alone, since asking for the pair decodes it.
        return peeked[1] if peeked && peeked[0] == Native.parse_position(@native)

        position, pair = Native.parse_peek(@native)
        Arguments.writable!(self)
        raise StopIteration, "iteration reached an end" unless position && pair

        @peeked = [position, pair]
        pair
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

      def into_owned
        ParseIntoOwned.__send__(:new, Native.parse_copy(@native))
      end

      private def walk(pairs)
        parse = Native.parse_copy(@native)
        while (at = Native.parse_next(parse))
          pairs << at[1]
        end
      end

      private def initialize_copy(source)
        super
        @native = Native.parse_copy(@native)
        @peeked = nil
        Enumerator.instance_method(:initialize).bind_call(self, &-> (pairs) { walk(pairs) })
      end

      private def marshal_dump
        [@start, @native]
      end

      private def marshal_load(state)
        start, native = state
        __send__(:initialize, start)
        @native = native
      end

      private def native
        @native
      end

      private def advance
        position, pair = Native.parse_next(@native)
        peeked = @peeked
        # The pair #peek answered is returned as the same object.
        (peeked && peeked[0] == position) ? peeked[1] : pair
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
