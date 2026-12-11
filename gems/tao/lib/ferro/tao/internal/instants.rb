# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0
#++

module Ferro
  module Tao
    module Instants # :nodoc:
      NANOSECONDS = 1_000_000_000

      def self.now
        Process.clock_gettime(Process::CLOCK_MONOTONIC)
      end

      def self.from_offset(offset)
        now + (offset.fdiv(NANOSECONDS))
      end

      def self.offset(instant)
        ((instant - now) * NANOSECONDS).round
      end

      def self.check(instant)
        case instant
        when Float then instant
        when Integer, Rational then instant.to_f
        else raise TypeError, "no implicit conversion of #{instant.class} into Float"
        end
      end
    end

    private_constant :Instants
  end
end
