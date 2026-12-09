# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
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

      def deconstruct
        _ = @fields
      end

      def to_a
        deconstruct
      end

      def ==(other)
        other.instance_of?(self.class) && (_ = other).deconstruct == deconstruct
      end

      def eql?(other)
        other.instance_of?(self.class) && (_ = other).deconstruct.eql?(deconstruct)
      end

      def hash
        [self.class, *@fields].hash
      end

      def <=>(other)
        Native.host_cmp(Arguments.host_parts(self), Arguments.host_parts(other)) if other.is_a?(Host)
      end

      def max(other)
        Ordering.greater?(self, other, Host) ? self : other
      end

      def min(other)
        Ordering.greater?(self, other, Host) ? other : self
      end

      def debug
        Native.host_debug(Arguments.host_parts(self))
      end

      def to_owned
        self
      end

      class Domain
        include TupleVariant
        include Host

        def initialize(domain)
          hold(-Native.text(domain))
        end
      end

      class Ipv4
        include TupleVariant
        include Host

        def initialize(address)
          hold(Arguments.ip_address(address, :ipv4?))
        end
      end

      class Ipv6
        include TupleVariant
        include Host

        def initialize(address)
          hold(Arguments.ip_address(address, :ipv6?))
        end
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
