# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0
#++

module Ferro
  module Tao
    module DeviceEvent
      module Record # :nodoc:
        include Variants::Fields
        include DeviceEvent

        def self.included(variant)
          super
          variant.private_class_method :new
        end

        private def initialize(fields, debug, kept)
          @debug = debug
          @kept = kept
          hold(fields)
        end

        def deconstruct_keys(keys)
          keys ? @fields.slice(*keys) : @fields
        end

        def ==(other)
          other.instance_of?(self.class) && other.deconstruct_keys(nil) == @fields
        end

        private attr_reader :kept # :nodoc:
      end
      private_constant :Record
    end
  end
end
