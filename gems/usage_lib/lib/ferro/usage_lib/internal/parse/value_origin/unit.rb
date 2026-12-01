# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT
#++

module Ferro
  module UsageLib
    module Parse
      module ValueOrigin
        class Unit # :nodoc:
          include Model::Frozen
          include ValueOrigin

          attr_reader :name

          private_class_method :new

          def initialize(name)
            @name = name
            freeze
          end
        end
        private_constant :Unit
      end
    end
  end
end
