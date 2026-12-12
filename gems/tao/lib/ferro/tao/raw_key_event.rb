# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0
#++

require_relative "key_code"
require_relative "element_state"

module Ferro
  module Tao
    class RawKeyEvent < ::Data.define(:physical_key, :state)
      def debug
        "RawKeyEvent { physical_key: #{physical_key.debug}, state: #{state.debug} }"
      end

      private def check_fields
        given = physical_key
        raise TypeError, "wrong argument type #{given.class} (expected Ferro::Tao::KeyCode)" unless given.is_a?(KeyCode)

        given = state
        raise TypeError, "wrong argument type #{given.class} (expected Ferro::Tao::ElementState)" unless given.is_a?(ElementState)
      end

      def with(**changes)
        changed = super
        changed.__send__(:check_fields) unless changed.equal?(self)
        changed
      end

      class << self
        def new(...)
          # @type var event: RawKeyEvent
          event = super
          event.__send__(:check_fields)
          event
        end
      end
    end
  end
end
