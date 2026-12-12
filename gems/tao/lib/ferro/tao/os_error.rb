# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0
#++

require_relative "error"

module Ferro
  module Tao
    class OsError < Error
      private_class_method :new

      def initialize(message, debug) # :nodoc:
        super(message)
        @debug = debug.freeze
      end

      def debug
        @debug
      end
    end
  end
end
