# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: Apache-2.0
#++

module Ferro
  module Kdl
    class KdlNode
      #--
      # SPDX-SnippetBegin
      # SPDX-License-Identifier: Apache-2.0
      # SPDX-SnippetCopyrightText: 2020 Kat Marchán
      # SPDX-SnippetComment: ChildrenIterMut and its docs from kdl 6.7.1
      #   src/node.rs:515-524, 544-548
      #++

      class ChildrenIterMut < Enumerator
        private_class_method :new

        def initialize(native, lending) # :nodoc:
          @native = native
          @lending = lending
          # A lambda rather than a block: Steep fails on a block given to
          # super, as ferro-global_hotkey's IterNames says.
          super(&-> (yielder) { @lending.walk(self, yielder) })
        end

        def next
          @lending.next(self)
        end

        def peek
          @lending.peek(self)
        end

        def next_values
          [self.next]
        end

        def peek_values
          [peek]
        end

        def rewind
          @lending.live!(self)
          raise TypeError, "can't rewind #{self.class}: kdl's ChildrenIterMut yields each item once"
        end

        def size
          @lending.live!(self)
          nil
        end

        def feed(value)
          @lending.live!(self)
          super
        end

        def debug
          Native.node_children_iter_mut_debug(@native, @lending.taken(self))
        end

        private def initialize_copy(_source)
          raise TypeError, "can't copy #{self.class}: kdl's ChildrenIterMut is not Clone"
        end
      end

      #--
      # SPDX-SnippetEnd
      #++
    end
  end
end
