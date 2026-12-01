# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

module Ferro
  module Time
    module Iter
      class Rev
        class Months < Rev # :nodoc:
          def max(*args, &block)
            return super unless Iter.__send__(:bare?, args, block)

            Arguments.month_of(Native.rev_ordered(native, :max))
          end

          def min(*args, &block)
            return super unless Iter.__send__(:bare?, args, block)

            Arguments.month_of(Native.rev_ordered(native, :min))
          end

          def is_sorted
            Native.rev_ordered(native, :is_sorted)
          end
        end
        private_constant :Months
      end
    end
  end
end
