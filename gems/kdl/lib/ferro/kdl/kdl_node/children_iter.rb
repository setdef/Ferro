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
      # SPDX-SnippetComment: ChildrenIter and its docs from kdl 6.7.1
      #   src/node.rs:504-513, 538-542
      #++

      class ChildrenIter < Enumerator
        private_class_method :new

        def initialize(native) # :nodoc:
          @native = native
          @items = children_of(native)
          @position = 0
          # A lambda rather than a block: Steep fails on a block given to
          # super, as ferro-global_hotkey's IterNames says.
          super(&-> (yielder) { walk(yielder) })
        end

        def next
          item = peek
          @position += 1
          item
        end

        def peek
          @items.fetch(@position) { raise StopIteration, "iteration reached an end" }
        end

        def next_values
          [self.next]
        end

        def peek_values
          [peek]
        end

        def rewind
          @position = 0
          self
        end

        def debug
          Native.node_children_iter_debug(@native, @position)
        end

        private def children_of(native)
          children = Native.node_children(native)
          children ? Snapshot.nodes(Native.document_nodes(children)) : []
        end

        private def walk(yielder)
          @items.drop(@position).each { |item| yielder << item }
        end

        private def initialize_copy(_source)
          raise TypeError, "can't copy #{self.class}: kdl's ChildrenIter is not Clone"
        end
      end

      #--
      # SPDX-SnippetEnd
      #++
    end
  end
end
