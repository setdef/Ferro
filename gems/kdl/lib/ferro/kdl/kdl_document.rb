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
    # SPDX-SnippetComment: KdlDocument and the docs of its readers, parse,
    #   and print methods from kdl 6.7.1 src/document.rs:22-29, 63-84,
    #   86-147, 160-200, 211-219, 336-376, 521-532, 554-561
    #++

    class KdlDocument
      include Owned

      def self.default
        new
      end

      def initialize # :nodoc:
        @native = Native.document_new
      end

      def self.parse(text)
        settle(Native.parse(text))
      end

      def self.parse_v2(text)
        settle(Native.parse_v2(text))
      end

      def self.from_str(text)
        settle(Native.from_str(text))
      end

      def self.settle(result)
        return wrap(result) if result.is_a?(Native::Document)

        input, fields = result
        raise Arguments.error(input, fields)
      end
      private_class_method :settle, :allocate

      def self.wrap(native) # :nodoc:
        allocate.tap { |instance| instance.instance_variable_set(:@native, native) }
      end
      private_class_method :wrap

      def span
        Snapshot.span(Native.document_span(native))
      end

      def set_span(span)
        writable!
        first, second, shape = Arguments.span(span)
        Native.document_set_span(native, first, second, shape)
      end

      def get(name)
        node = Native.document_get(native, name)
        node && Snapshot.node(node)
      end

      def get_arg(name)
        parts = Native.document_get_arg(native, name)
        parts && Snapshot.value(parts)
      end

      def iter_args(name)
        values = Snapshot.values(Native.document_iter_args(native, name))
        Enumerator.new { |yielder| values.each { |value| yielder << value } }
      end

      def iter_dash_args(name)
        values = Snapshot.values(Native.document_iter_dash_args(native, name))
        Enumerator.new { |yielder| values.each { |value| yielder << value } }
      end

      def each
        return enum_for(:each) unless block_given?

        Native.document_nodes(native).each { |node| yield KdlNode.__send__(:wrap, node) }
        self
      end

      def nodes
        Snapshot.nodes(Native.document_nodes(native))
      end

      def format
        fields = Native.document_format(native)
        fields && Snapshot.document_format(fields)
      end

      def set_format(format)
        writable!
        format = Arguments.typed(KdlDocumentFormat, format)
        Native.document_set_format(native, format.leading, format.trailing)
      end

      def clear_format
        writable!
        Native.document_clear_format(native)
      end

      def clear_format_recursive
        writable!
        Native.document_clear_format_recursive(native)
      end

      def autoformat
        writable!
        Native.document_autoformat(native)
      end

      def autoformat_no_comments
        writable!
        Native.document_autoformat_no_comments(native)
      end

      def autoformat_config(config)
        writable!
        config = Arguments.typed(FormatConfig, config)
        Native.document_autoformat_config(native, (_ = config).__send__(:native))
      end

      def ensure_v2
        writable!
        Native.document_ensure_v2(native)
      end

      def get_mut(name, &)
        return get(name) unless block_given?

        lend_copy(
          :get_mut,
          lambda {
            node = Native.document_get_owned(native, name)
            node && KdlNode.__send__(:wrap, node)
          },
          -> (copy) { Native.document_return_node(native, name, (_ = copy).__send__(:native)) },
          &
        )
      end

      def get_arg_mut(name, &)
        return get_arg(name) unless block_given?

        lend_value(
          :get_arg_mut,
          lambda {
            value = get_arg(name)
            [!value.nil?, value]
          },
          -> (value) { Native.document_return_arg(native, name, (_ = Arguments.typed(KdlValue, value)).__send__(:parts)) },
          &
        )
      end

      def nodes_mut(&)
        return nodes unless block_given?

        _ = lend_copy(
          :nodes_mut,
          -> { Native.document_nodes_owned(native).map { |node| KdlNode.__send__(:wrap, node) } },
          -> (copy) { Native.document_return_nodes(native, Owned.hold_all(_ = copy, KdlNode)) },
          &
        )
      end

      def format_mut(&)
        return format unless block_given?

        lend_value(
          :format_mut,
          lambda {
            current = format
            [!current.nil?, current]
          },
          lambda { |format|
            format = Arguments.typed(KdlDocumentFormat, format)
            Native.document_return_format(native, format.leading, format.trailing)
          },
          &
        )
      end

      def len
        Native.document_len(native)
      end

      def is_empty
        Native.document_is_empty(native)
      end

      def to_s
        Native.document_to_s(native)
      end

      def debug
        Native.document_debug(native)
      end

      def ==(other)
        other.is_a?(KdlDocument) && Native.document_eq(native, other.__send__(:native))
      end
      alias eql? ==

      def hash
        Native.document_hash(native)
      end

      private attr_reader :native # :nodoc:
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
