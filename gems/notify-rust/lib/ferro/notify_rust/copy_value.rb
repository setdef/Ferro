# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

module Ferro
  module NotifyRust
    module CopyValue # :nodoc:
      def dup
        self
      end

      def clone(freeze: true)
        raise ArgumentError, "can't unfreeze #{self.class}" if freeze == false

        self
      end
    end

    private_constant :CopyValue
  end
end
