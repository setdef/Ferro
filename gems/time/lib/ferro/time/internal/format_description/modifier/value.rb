# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

module Ferro
  module Time
    module FormatDescription
      module Modifier
        module Value # :nodoc:
          include HashByIdentity

          def initialize(**fields)
            kinds = self.class.const_get(:KINDS)
            fields.each { |name, value| Arguments.modifier_field(kinds.fetch(name), value) }
            super
          end

          def debug
            Native.format_item_debug(2, __send__(:encode))
          end

          private def encode
            kinds = self.class.const_get(:KINDS)
            [Arguments.variant_key(CLASSES, self.class).to_s] + kinds.keys.map { |name| Arguments.encode_field(__send__(name)) }
          end
        end
        private_constant :Value
      end
    end
  end
end
