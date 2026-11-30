# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

module Ferro
  module NotifyRust
    module HashByIdentity # :nodoc:
      def eql?(other)
        equal?(other)
      end

      def hash
        Kernel.instance_method(:hash).bind_call(self)
      end
    end

    module ByIdentity # :nodoc:
      include HashByIdentity

      def ==(other)
        equal?(other)
      end
    end

    private_constant :HashByIdentity, :ByIdentity
  end
end
