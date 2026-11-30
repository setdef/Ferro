# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: Apache-2.0 OR MIT
#++

module Ferro
  module GlobalHotkey
    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: Apache-2.0 OR MIT
    # SPDX-SnippetCopyrightText: 2022-2022 Tauri Programme within The Commons Conservancy
    # SPDX-SnippetComment: GlobalHotKeyManager, its platform notes, and the
    #   crate example from global-hotkey 0.10.0 src/lib.rs:15-33, 135-163
    #++

    class GlobalHotKeyManager
      def initialize
        @manager = GlobalHotkey.__send__(:settle, Native.manager_new)
      end

      def initialize_copy(_original) # :nodoc:
        raise TypeError, "allocator undefined for #{self.class}"
      end

      def register(hotkey)
        GlobalHotkey.__send__(:settle, Native.manager_register(@manager, GlobalHotkey.__send__(:parts, hotkey)))
      end

      def unregister(hotkey)
        GlobalHotkey.__send__(:settle, Native.manager_unregister(@manager, GlobalHotkey.__send__(:parts, hotkey)))
      end

      def register_all(hotkeys)
        GlobalHotkey.__send__(:settle, Native.manager_register_all(@manager, list(hotkeys)))
      end

      def unregister_all(hotkeys)
        GlobalHotkey.__send__(:settle, Native.manager_unregister_all(@manager, list(hotkeys)))
      end

      private def list(hotkeys)
        array = Array.try_convert(hotkeys)
        raise TypeError, "no implicit conversion of #{hotkeys.class} into Array" unless array

        array.map { |hotkey| GlobalHotkey.__send__(:parts, hotkey) }
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
