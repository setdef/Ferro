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
    # SPDX-SnippetComment: KdlDocument and the docs of its parse and print
    #   methods from kdl 6.7.1 src/document.rs:22-29, 336-376, 521-532
    #++

    class KdlDocument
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
        return new(result) if result.is_a?(Native::Document)

        input, fields = result
        raise Arguments.error(input, fields)
      end
      private_class_method :settle, :new, :allocate

      def initialize(native) # :nodoc:
        @native = native.freeze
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
