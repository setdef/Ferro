# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require "ferro/rfd/ferro_rfd"
require_relative "internal/builder"
require_relative "message_level"
require_relative "message_buttons"
require_relative "message_dialog_result"

module Ferro
  module Rfd
    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: MIT
    # SPDX-SnippetCopyrightText: 2022 Bartłomiej Maryńczak
    # SPDX-SnippetComment: MessageDialog and its docs from rfd 0.18.0
    #   src/message_dialog.rs:9-85, and the crate docs in src/lib.rs:38-98
    #++

    class MessageDialog
      include Builder

      def initialize
        @consumed_by = nil
        @no_clone = Native.no_clone
        @level = MessageLevel.default
        @title = nil
        @description = nil
        @buttons = MessageButtons.default
        @parent = nil
      end

      def self.default
        new
      end

      def set_level(level)
        live!
        MessageLevel.__send__(:variant, level)
        @level = level
        self
      end

      def set_title(text)
        live!
        @title = Rfd.__send__(:string, text)
        self
      end

      def set_description(text)
        live!
        @description = Rfd.__send__(:string, text)
        self
      end

      def set_buttons(btn)
        live!
        MessageButtons.__send__(:variant, btn)
        @buttons = btn
        self
      end

      def set_parent(parent)
        live!
        @parent = Rfd.__send__(:parent_pair, parent)
        self
      end

      def show
        consume("MessageDialog#show")
        MessageDialogResult.__send__(:from_native, Native.message_dialog(settings))
      end

      def debug
        live!
        Native.message_dialog_debug(settings)
      end

      private def settings
        [
          MessageLevel.__send__(:variant, @level),
          @title,
          @description,
          MessageButtons.__send__(:variant, @buttons),
          @parent,
]
      end

      private def keep(settings)
        level, @title, @description, buttons, @parent = settings
        @level = MessageLevel.__send__(:from_native, level)
        @buttons = MessageButtons.__send__(:from_native, buttons)
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
