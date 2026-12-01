# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT
#++

module Ferro
  module Rfd
    module MessageDialogResult
      class Value # :nodoc:
        include MessageDialogResult

        private_class_method :new

        def initialize(name)
          @name = name
          freeze
        end

        private def initialize_copy(original)
          super
          freeze
        end

        private def marshal_dump
          @name
        end

        private def marshal_load(name)
          initialize(name)
        end

        private attr_reader :name
      end
      private_constant :Value
    end
  end
end
