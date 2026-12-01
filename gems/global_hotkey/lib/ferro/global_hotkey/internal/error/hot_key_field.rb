# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: Apache-2.0 OR MIT
#++

module Ferro
  module GlobalHotkey
    class Error
      module HotKeyField # :nodoc:
        private def check(hotkey)
          case hotkey
          when Hotkey::HotKey then hotkey
          else raise TypeError, "wrong argument type #{hotkey.class} (expected #{Hotkey::HotKey})"
          end
        end

        private def native_field
          GlobalHotkey.__send__(:parts, @field)
        end
      end
      private_constant :HotKeyField
    end
  end
end
