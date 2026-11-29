# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

module Ferro
  module NotifyRust
    # What a frozen class whose Rust type is +Copy+ shares: +dup+ and
    # +clone+ answer the value itself, as for an +Integer+, since a Rust
    # copy cannot be told from its original. A copy Ruby made would be a
    # second object for the same value, and an unfrozen one if
    # <tt>clone(freeze: false)</tt> were allowed. Private to the gem.
    module CopyValue # :nodoc:
      # The value itself.
      def dup
        self
      end

      # The value itself. Asking for an unfrozen clone raises
      # +ArgumentError+, as it does for an +Integer+, since the value is
      # frozen.
      #
      # [freeze] +true+, +false+, or +nil+, as Object#clone takes it.
      def clone(freeze: true)
        raise ArgumentError, "can't unfreeze #{self.class}" if freeze == false

        self
      end
    end

    private_constant :CopyValue
  end
end
