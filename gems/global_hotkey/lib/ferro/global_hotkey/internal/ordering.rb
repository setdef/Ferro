# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0 OR MIT
#++

module Ferro
  module GlobalHotkey
    module Ordering # :nodoc:
      def self.greater?(receiver, other, type = (_ = receiver).class)
        operand = _ = other
        raise TypeError, "wrong argument type #{operand.class} (expected #{type})" unless operand.is_a?(type)

        ((_ = receiver) <=> operand).positive?
      end
    end

    private_constant :Ordering
  end
end
