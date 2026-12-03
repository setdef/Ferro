# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: Apache-2.0
#++

module Ferro
  module Kdl
    module KdlValue
      class Unit # :nodoc:
        include KdlValue

        def initialize
          freeze
        end

        def marshal_dump
          nil
        end

        def marshal_load(_nothing)
          freeze
        end

        private def native_parts
          [NULL, nil]
        end

        private def initialize_copy(original)
          super
          freeze
        end
      end
      private_constant :Unit
    end
  end
end
