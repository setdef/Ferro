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
    # SPDX-SnippetComment: KdlEntry, its readers, and their docs from kdl
    #   6.7.1 src/entry.rs:9-124, 154-162, 196-216, 404-476
    #++

    class KdlEntry
      def self.parse(text)
        settle(Native.entry_parse(text))
      end

      def self.from_str(text)
        settle(Native.entry_from_str(text))
      end

      def self.settle(result)
        return new(result) if result.is_a?(Native::Entry)

        input, fields = result
        raise Arguments.error(input, fields)
      end
      private_class_method :settle, :new, :allocate

      def initialize(native) # :nodoc:
        @native = native.freeze
      end

      def name
        identifier = Native.entry_name(native)
        identifier && Snapshot.identifier(identifier)
      end

      def ty
        identifier = Native.entry_ty(native)
        identifier && Snapshot.identifier(identifier)
      end

      def value
        Snapshot.value(Native.entry_value(native))
      end

      def span
        Snapshot.span(Native.entry_span(native))
      end

      def format
        fields = Native.entry_format(native)
        fields && Snapshot.entry_format(fields)
      end

      def len
        Native.entry_len(native)
      end

      def is_empty
        Native.entry_is_empty(native)
      end

      def to_s
        Native.entry_to_s(native)
      end

      def debug
        Native.entry_debug(native)
      end

      def ==(other)
        other.is_a?(KdlEntry) && Native.entry_eq(native, other.__send__(:native))
      end
      alias eql? ==

      def hash
        Native.entry_hash(native)
      end

      private attr_reader :native # :nodoc:
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
