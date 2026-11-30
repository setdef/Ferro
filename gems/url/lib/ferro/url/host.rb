# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "ipaddr"
require "socket"

module Ferro
  module Url
    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: MIT OR Apache-2.0
    # SPDX-SnippetCopyrightText: 2013-2025 The rust-url developers
    # SPDX-SnippetComment: Host, its variants, their docs, and its methods
    #   from url 2.5.9 src/host.rs:43-212
    #++

    module Host
      include Comparable

      def self.parse(input)
        Arguments.host(Native.host_parse(input))
      end

      def self.parse_opaque(input)
        Arguments.host(Native.host_parse_opaque(input))
      end

      def to_s
        Native.host_to_s(Arguments.host_parts(self))
      end

      def ==(other)
        Data.instance_method(:==).bind_call(self, other)
      end

      def <=>(other)
        Native.host_cmp(Arguments.host_parts(self), Arguments.host_parts(other)) if other.is_a?(Host)
      end

      def debug
        Native.host_debug(Arguments.host_parts(self))
      end

      def to_owned
        self
      end

      class Domain < Data.define(:domain)
        include Host
      end

      class Ipv4 < Data.define(:address)
        include Host
      end

      class Ipv6 < Data.define(:address)
        include Host
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
