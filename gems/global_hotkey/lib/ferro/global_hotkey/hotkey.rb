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
    # SPDX-SnippetComment: the hotkey module's docs and CMD_OR_CTRL from
    #   global-hotkey 0.10.0 src/hotkey.rs:5-36
    #++

    module Hotkey
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end

require_relative "hotkey/hot_key_parse_error"
require_relative "hotkey/modifiers"
require_relative "hotkey/code"
require_relative "hotkey/hot_key"

module Ferro
  module GlobalHotkey
    module Hotkey
      #--
      # SPDX-SnippetBegin
      # SPDX-License-Identifier: Apache-2.0 OR MIT
      # SPDX-SnippetCopyrightText: 2022-2022 Tauri Programme within The Commons Conservancy
      # SPDX-SnippetComment: CMD_OR_CTRL from global-hotkey 0.10.0
      #   src/hotkey.rs:33-36
      #++

      CMD_OR_CTRL = Modifiers.from_bits_retain(Native.cmd_or_ctrl)

      #--
      # SPDX-SnippetEnd
      #++
    end
  end
end
