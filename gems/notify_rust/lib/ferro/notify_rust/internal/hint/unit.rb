# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

module Ferro
  module NotifyRust
    module Hint
      class Unit # :nodoc:
        include UnitVariant
        include Hint

        def initialize(name)
          @name = name
          freeze
        end

        private def to_native
          [@name]
        end
      end
      private_constant :Unit
    end
  end
end
