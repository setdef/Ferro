# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT
#++

module Ferro
  module UsageLib
    class Spec
      module ConfigType
        module Base
          class Unit # :nodoc:
            include Model::Frozen
            include Base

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
end
