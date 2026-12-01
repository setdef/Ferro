# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

module Ferro
  module Time
    module FormatDescription
      module Modifier
        class Enum # :nodoc:
          private_class_method :new

          def initialize(index, name)
            @index = index
            @name = name
            freeze
          end

          def debug
            Native.modifier_enum_debug(self.class.name.to_s.split("::").last.to_s.to_sym, @index)
          end

          def dup
            self
          end

          def clone(freeze: true)
            raise ArgumentError, "can't unfreeze #{self.class.name}" if freeze == false

            self
          end

          private attr_reader :index
        end
        private_constant :Enum
      end
    end
  end
end
