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
    end

    class KdlNode
      def self.parse_v1(text)
        settle(Native.node_parse_v1(text))
      end
    end

    class KdlEntry
      def self.parse_v1(text)
        settle(Native.entry_parse_v1(text))
      end
    end

    class KdlIdentifier
      def self.parse_v1(text)
        settle(Native.identifier_parse_v1(text))
      end
    end
  end
end
