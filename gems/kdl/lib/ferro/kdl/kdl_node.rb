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
      include Owned

      def initialize(name) # :nodoc:
        @native = Native.node_new(KdlIdentifier.from(name).__send__(:native))
      end

      def self.parse(text)
        settle(Native.node_parse(text))
      end

      def self.from_str(text)
        settle(Native.node_from_str(text))
      end

      def self.settle(result)
        return wrap(result) if result.is_a?(Native::Node)

        input, fields = result
        raise Arguments.error(input, fields)
      end
      private_class_method :settle, :allocate

      def self.wrap(native) # :nodoc:
        allocate.tap { |instance| instance.instance_variable_set(:@native, native) }
      end
      private_class_method :wrap

      def name
        Snapshot.identifier(Native.node_name(native))
      end

      def set_name(name)
        writable!
        Native.node_set_name(native, KdlIdentifier.from(name).__send__(:native))
      end

      def ty
        identifier = Native.node_ty(native)
        identifier && Snapshot.identifier(identifier)
      end

      def set_ty(ty)
        writable!
        Native.node_set_ty(native, KdlIdentifier.from(ty).__send__(:native))
      end

      def span
        Snapshot.span(Native.node_span(native))
      end

      def set_span(span)
        writable!
        first, second, shape = Arguments.span(span)
        Native.node_set_span(native, first, second, shape)
      end

      def children
        document = Native.node_children(native)
        document && Snapshot.document(document)
      end

      def set_children(children)
        writable!
        Native.node_set_children(native, Arguments.typed(KdlDocument, children).__send__(:native))
      end

      def clear_children
        writable!
        Native.node_clear_children(native)
      end

      def format
        fields = Native.node_format(native)
        fields && Snapshot.node_format(fields)
      end

      def set_format(format)
        writable!
        Native.node_set_format(native, Arguments.typed(KdlNodeFormat, format).deconstruct)
      end

      def clear_format
        writable!
        Native.node_clear_format(native)
      end

      def clear_format_recursive
        writable!
        Native.node_clear_format_recursive(native)
      end

      def autoformat
        writable!
        Native.node_autoformat(native)
      end

      def autoformat_no_comments
        writable!
        Native.node_autoformat_no_comments(native)
      end

      def autoformat_config(config)
        writable!
        config = Arguments.typed(FormatConfig, config)
        Native.node_autoformat_config(native, (_ = config).__send__(:native))
      end

      def ensure_v2
        writable!
        Native.node_ensure_v2(native)
      end

      def clear
        writable!
        Native.node_clear(native)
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

      def name_mut(&)
        return name unless block_given?

        _ = lend_copy(
          :name_mut,
          -> { KdlIdentifier.__send__(:wrap, Native.node_name(native)) },
          -> (copy) { Native.node_return_name(native, (_ = copy).__send__(:native)) },
          &
        )
      end

      def ty_mut(&)
        return ty unless block_given?

        lend_value(
          :ty_mut,
          -> { [true, ty] },
          -> (ty) { Native.node_return_ty(native, (_ = ty).nil? ? nil : Arguments.typed(KdlIdentifier, ty).__send__(:native)) },
          &
        )
      end

      def entries_mut(&)
        return entries unless block_given?

        _ = lend_copy(
          :entries_mut,
          -> { Native.node_entries_owned(native).map { |entry| KdlEntry.__send__(:wrap, entry) } },
          -> (copy) { Native.node_return_entries(native, Owned.hold_all(_ = copy, KdlEntry)) },
          &
        )
      end

      def entry_mut(key, &)
        parts = (_ = NodeKey.from(key)).__send__(:parts)
        return entry(key) unless block_given?

        lend_copy(
          :entry_mut,
          lambda {
            entry = Native.node_entry_owned(native, parts)
            entry && KdlEntry.__send__(:wrap, entry)
          },
          -> (copy) { Native.node_return_entry(native, parts, (_ = copy).__send__(:native)) },
          &
        )
      end

      def get_mut(key, &)
        parts = (_ = NodeKey.from(key)).__send__(:parts)
        return get(key) unless block_given?

        lend_value(
          :get_mut,
          lambda {
            value = get(key)
            [!value.nil?, value]
          },
          -> (value) { Native.node_return_value(native, parts, Arguments.typed(KdlValue, value).__send__(:parts)) },
          &
        )
      end

      def children_mut(&)
        return children unless block_given?

        lend_value(
          :children_mut,
          -> { [true, children] },
          lambda { |children|
            Native.node_return_children(native,
              (_ = children).nil? ? nil : Arguments.typed(KdlDocument, children).__send__(:native))
          },
          &
        )
      end

      def ensure_children(&)
        writable!
        unless block_given?
          Native.node_ensure_children(native)
          return _ = children
        end

        lend = -> { Native.node_lend_ensured_children(native, borrower(:ensure_children)) }
        write = -> (document) { Native.node_return_ensured_children(native, (_ = document).__send__(:native)) }
        Loan.during(native, lend) do |loan, lent|
          give(KdlDocument.__send__(:wrap, lent), -> (copy) { loan.finish { stored(write, copy) } }, &)
        end
      end

      def format_mut(&)
        return format unless block_given?

        lend_value(
          :format_mut,
          lambda {
            current = format
            [!current.nil?, current]
          },
          -> (format) { Native.node_return_format(native, Arguments.typed(KdlNodeFormat, format).deconstruct) },
          &
        )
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

      def []=(key, value)
        writable!
        parts = (_ = Arguments.typed(KdlValue, value)).__send__(:parts)
        case key
        when ::Integer then Native.node_index_set(native, key, parts)
        when ::String then Native.node_key_set(native, key, parts)
        else raise TypeError, "no implicit conversion of #{Arguments.shown(key)} into Integer or String"
        end
      end

      def push(entry)
        writable!
        Native.node_push(native, KdlEntry.from(entry).__send__(:native))
      end

      def insert(key, entry)
        writable!
        replaced = Native.node_insert(native, (_ = NodeKey.from(key)).__send__(:parts),
          KdlEntry.from(entry).__send__(:native))
        replaced && KdlEntry.__send__(:wrap, replaced)
      end

      def remove(key)
        writable!
        removed = Native.node_remove(native, (_ = NodeKey.from(key)).__send__(:parts))
        removed && KdlEntry.__send__(:wrap, removed)
      end

      def retain(keep = nil, &block)
        keep = Arguments.closure("keep", keep, block)
        on_loan(:retain) do |loan|
          answers = entries.map { |entry| keep.call(entry) ? true : false }
          loan.finish do
            writable!
            Native.node_return_retained(native, answers)
          end
        end
      end

      def sort_by(compare = nil, &block)
        sort(:sort_by, Arguments.closure("compare", compare, block))
      end

      def sort_by_key(f = nil, &block)
        sort(:sort_by_key, Arguments.closure("f", f, block))
      end

      private def sort(method, closure)
        on_loan(method) do |loan|
          sorted = if method == :sort_by
            Native.node_sort_by(native, entries, _ = closure)
          else
            Native.node_sort_by_key(native, entries, _ = closure)
          end
          loan.finish do
            writable!
            Native.node_return_entries(native, sorted)
          end
        end
        nil
      end

      def iter
        EntryIter.__send__(:new, native)
      end

      def iter_mut(&)
        return iter unless block_given?

        lend_iterator(
          EntryIterMut,
          :iter_mut,
          lambda { |index|
            entry = Native.node_entry_owned_at(native, index)
            entry && KdlEntry.__send__(:wrap, entry)
          },
          -> (index, copy) { Native.node_return_entry_at(native, index, (_ = copy).__send__(:native)) },
          &
        )
      end

      def iter_children
        ChildrenIter.__send__(:new, native)
      end

      def iter_children_mut(&)
        return iter_children unless block_given?

        lend_iterator(
          ChildrenIterMut,
          :iter_children_mut,
          lambda { |index|
            child = Native.node_child_owned_at(native, index)
            child && KdlNode.__send__(:wrap, child)
          },
          -> (index, copy) { Native.node_return_child_at(native, index, (_ = copy).__send__(:native)) },
          &
        )
      end

      private def lend_iterator(kind, method, read, write)
        on_loan(method) do |loan|
          store = lambda { |index, item, failing|
            give_back(item, -> (copy) { loan.keep { stored(write.curry[index], copy) } }, failing)
          }
          lending = Lending.new(read, store, "KdlNode##{method}")
          outer = $!
          begin
            yield kind.__send__(:new, native, lending)
          ensure
            lending.finish(!$!.equal?(outer))
          end
        end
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
