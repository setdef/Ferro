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

      class Parse < Enumerator
        private_class_method :new

        def initialize(native) # :nodoc:
          @start = native
          @native = Native.parse_copy(native)
          @peeked = nil
          # A lambda rather than a block: Steep fails on a block given to
          # super, as ferro-global-hotkey's IterNames says.
          super(&-> (pairs) { walk(pairs) })
        end

        def next
          pair = peek
          @peeked = nil
          pair
        end

        def peek
          @peeked ||= Native.parse_next(@native)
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

        def into_owned
          snapshot = Native.parse_copy(@native)
          peeked = @peeked
          Enumerator.new(&-> (pairs) { Parse.__send__(:walk_from, snapshot, peeked, pairs) })
        end

        def self.walk_from(native, peeked, pairs)
          pairs << peeked if peeked
          parse = Native.parse_copy(native)
          while (pair = Native.parse_next(parse))
            pairs << pair
          end
        end
        private_class_method :walk_from

        private def walk(pairs)
          Parse.__send__(:walk_from, @native, @peeked, pairs)
        end

        private def initialize_copy(source)
          super
          @native = Native.parse_copy(source.__send__(:native))
          Enumerator.instance_method(:initialize).bind_call(self, &-> (pairs) { walk(pairs) })
        end

        private def marshal_dump
          [@start, @native, @peeked]
        end

        private def marshal_load(state)
          start, native, peeked = state
          __send__(:initialize, start)
          @native = native
          @peeked = peeked
        end

        private attr_reader :native # :nodoc:
      end

      #--
      # SPDX-SnippetEnd
      #++
    end
  end
end
