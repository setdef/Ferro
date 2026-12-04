# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: Apache-2.0
#++

module Ferro
  module Kdl
    module Snapshot # :nodoc:
      def self.span(pair)
        offset, length = pair
        offset...(offset + length)
      end

      def self.identifier(native)
        KdlIdentifier.__send__(:wrap, native).freeze
      end

      def self.document(native)
        KdlDocument.__send__(:wrap, native.freeze).freeze
      end

      def self.node(native)
        KdlNode.__send__(:wrap, native.freeze).freeze
      end

      def self.nodes(natives)
        natives.map { |native| node(native) }.freeze
      end

      def self.entry(native)
        KdlEntry.__send__(:wrap, native.freeze).freeze
      end

      def self.entries(natives)
        natives.map { |native| entry(native) }.freeze
      end

      VARIANTS = [KdlValue::String, KdlValue::Integer, KdlValue::Float, KdlValue::Bool].freeze

      def self.value(parts)
        tag, field = parts
        variant = VARIANTS[tag]
        variant ? variant.new(_ = field) : KdlValue::Null
      end

      def self.values(all_parts)
        all_parts.map { |parts| value(parts) }.freeze
      end

      def self.document_format(fields)
        KdlDocumentFormat.new(leading: -fields[0], trailing: -fields[1])
      end

      def self.node_format(fields)
        (_ = KdlNodeFormat).new(*fields.map(&:-@))
      end

      def self.entry_format(fields_and_keep)
        fields, autoformat_keep = fields_and_keep
        (_ = KdlEntryFormat).new(*fields.map(&:-@), autoformat_keep)
      end
    end

    private_constant :Snapshot
  end
end
