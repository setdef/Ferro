# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0
#++

module Ferro
  module Tao
    module ElementState
      class Value # :nodoc:
        include Variants::Unit
        include ElementState

        private_class_method :new

        def initialize(name)
          hold(name)
        end
      end
      private_constant :Value
    end
  end
end
