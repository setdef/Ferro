# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0
#++

require_relative "error"

module Ferro
  module Tao
    class HandleError < Error
      def self.answered(variant, text) # :nodoc:
        case variant
        when "NotSupported" then NotSupported.new
        when "Unavailable" then Unavailable.new
        else new(text)
        end
      end
      private_class_method :answered

      class NotSupported < HandleError
        def initialize(message = "the underlying handle cannot be represented using the types in this crate")
          super
        end

        def debug
          "NotSupported"
        end
      end

      class Unavailable < HandleError
        def initialize(message = "the underlying handle is not available")
          super
        end

        def debug
          "Unavailable"
        end
      end
    end
  end
end
