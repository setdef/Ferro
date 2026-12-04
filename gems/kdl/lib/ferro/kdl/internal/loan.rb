# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: Apache-2.0
#++

module Ferro
  module Kdl
    class Loan # :nodoc:
      def self.during(native, lend)
        loan = new(native)
        begin
          lent = Thread.handle_interrupt(Object => :never) { loan.start(lend) } # steep:ignore UnexpectedBlockGiven
          yield loan, lent
        ensure
          Thread.handle_interrupt(Object => :never) { loan.release } # steep:ignore UnexpectedBlockGiven
        end
      end

      def initialize(native)
        @native = native
        @open = false
      end

      def start(lend)
        lent = lend.call
        @open = true
        lent
      end

      def finish
        Thread.handle_interrupt(Object => :never) do # steep:ignore UnexpectedBlockGiven
          stored = yield
          @open = false
          stored
        end
      end

      def keep(&)
        Thread.handle_interrupt(Object => :never, &) # steep:ignore UnexpectedBlockGiven
      end

      def release
        Native.release(@native) if @open
        @open = false
      end
    end

    private_constant :Loan
  end
end
