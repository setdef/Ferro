# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: Apache-2.0
#++

module Ferro
  module Kdl
    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: Apache-2.0
    # SPDX-SnippetCopyrightText: 2020 Kat Marchán
    # SPDX-SnippetComment: KdlNode, its readers, and their docs from kdl
    #   6.7.1 src/node.rs:18-125, 150-186, 216-262, 330-350, 550-571,
    #   781-801, 812-824
    #++

    class KdlNode
      def self.parse(text)
        settle(Native.node_parse(text))
      end

      def self.from_str(text)
        settle(Native.node_from_str(text))
      end

      def self.settle(result)
        return new(result) if result.is_a?(Native::Node)

        input, fields = result
        raise Arguments.error(input, fields)
      end
      private_class_method :settle, :new, :allocate

      def initialize(native) # :nodoc:
        @native = native.freeze
      end

      def name
        Snapshot.identifier(Native.node_name(native))
      end

      def ty
        identifier = Native.node_ty(native)
        identifier && Snapshot.identifier(identifier)
      end

      def span
        Snapshot.span(Native.node_span(native))
      end

      def children
        document = Native.node_children(native)
        document && Snapshot.document(document)
      end

      def format
        fields = Native.node_format(native)
        fields && Snapshot.node_format(fields)
      end

      def entries
        Snapshot.entries(Native.node_entries(native))
      end

      def entry(key)
        entry = Native.node_entry(native, (_ = NodeKey.from(key)).__send__(:parts))
        entry && Snapshot.entry(entry)
      end

      def get(key)
        parts = Native.node_get(native, (_ = NodeKey.from(key)).__send__(:parts))
        parts && Snapshot.value(parts)
      end

      def [](key)
        case key
        when ::Integer
          get(key) || raise(IndexError, Native::ARGUMENT_OUT_OF_RANGE)
        when ::String
          get(key) || raise(KeyError.new(Native::NO_SUCH_PROPERTY, receiver: self, key:))
        else
          raise TypeError, "no implicit conversion of #{Arguments.shown(key)} into Integer or String"
        end
      end

      def iter
        EntryIter.__send__(:new, native)
      end

      def iter_children
        ChildrenIter.__send__(:new, native)
      end

      def len
        Native.node_len(native)
      end

      def is_empty
        Native.node_is_empty(native)
      end

      def to_s
        Native.node_to_s(native)
      end

      def debug
        Native.node_debug(native)
      end

      def ==(other)
        other.is_a?(KdlNode) && Native.node_eq(native, other.__send__(:native))
      end
      alias eql? ==

      def hash
        Native.node_hash(native)
      end

      private attr_reader :native # :nodoc:
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
