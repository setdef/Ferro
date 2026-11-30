# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

module Ferro
  module Time
    module HashByIdentity # :nodoc:
      def eql?(other)
        equal?(other)
      end

      def hash
        Kernel.instance_method(:hash).bind_call(self)
      end
    end
    private_constant :HashByIdentity
  end
end
