# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: Apache-2.0
#++

module Ferro
  module Kdl
    module Owned # :nodoc:
      private def initialize_copy(source)
        super
        @native = source.__send__(:native).dup
      end

      private def initialize_clone(source, freeze: nil)
        super
        @native.freeze if freeze || (freeze.nil? && source.frozen?)
      end

      private def writable!
        raise FrozenError.new("can't modify frozen #{self.class}: #{inspect}", receiver: self) if frozen?
      end
    end

    private_constant :Owned
  end
end
