# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

module Ferro
  module Arboard
    module ByIdentity # :nodoc:
      def ==(other)
        equal?(other)
      end

      def eql?(other)
        equal?(other)
      end

      def hash
        Kernel.instance_method(:hash).bind_call(self)
      end
    end
    private_constant :ByIdentity
  end
end
