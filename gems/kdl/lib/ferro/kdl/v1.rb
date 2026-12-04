# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: Apache-2.0
#++

module Ferro
  module Kdl
    class KdlDocument
      def self.parse_v1(text)
        settle(Native.parse_v1(text))
      end

      def self.v1_to_v2(text)
        converted(Native.v1_to_v2(text))
      end

      def self.v2_to_v1(text)
        converted(Native.v2_to_v1(text))
      end

      def self.converted(result)
        return result if result.is_a?(::String)

        input, fields = result
        raise Arguments.error(input, fields)
      end
      private_class_method :converted

      def ensure_v1
        writable!
        Native.document_ensure_v1(native)
      end
    end

    class KdlNode
      def self.parse_v1(text)
        settle(Native.node_parse_v1(text))
      end

      def ensure_v1
        writable!
        Native.node_ensure_v1(native)
      end
    end

    class KdlEntry
      def self.parse_v1(text)
        settle(Native.entry_parse_v1(text))
      end

      def ensure_v1
        writable!
        Native.entry_ensure_v1(native)
      end
    end

    class KdlIdentifier
      def self.parse_v1(text)
        settle(Native.identifier_parse_v1(text))
      end
    end
  end
end
