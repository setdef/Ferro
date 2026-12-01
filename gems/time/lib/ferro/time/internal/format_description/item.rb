# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

module Ferro
  module Time
    module FormatDescription
      module Item # :nodoc:
        include TupleVariant

        private def check(field)
          Arguments.item_field(_ = self, _ = field)
        end

        def debug
          Native.format_item_debug(0, Arguments.encode_item(_ = self))
        end
      end
      private_constant :Item
    end
  end
end
