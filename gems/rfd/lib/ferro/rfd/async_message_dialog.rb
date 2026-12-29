# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require "ferro/rfd/ferro_rfd"
require_relative "internal/builder"
require_relative "message_dialog"
require_relative "future"

module Ferro
  module Rfd
    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: MIT
    # SPDX-SnippetCopyrightText: 2022 Bartłomiej Maryńczak
    # SPDX-SnippetComment: AsyncMessageDialog and its docs from rfd 0.18.0
    #   src/message_dialog.rs:87-151, examples/msg.rs
    #++

    class AsyncMessageDialog
      include Builder

      def initialize
        @consumed_by = nil
        @message_dialog = MessageDialog.new
      end

      def self.default
        new
      end

      def set_level(level)
        live!
        @message_dialog = @message_dialog.dup.set_level(level)
        self
      end

      def set_title(text)
        live!
        @message_dialog = @message_dialog.dup.set_title(text)
        self
      end

      def set_description(text)
        live!
        @message_dialog = @message_dialog.dup.set_description(text)
        self
      end

      def set_buttons(btn)
        live!
        @message_dialog = @message_dialog.dup.set_buttons(btn)
        self
      end

      def set_parent(parent)
        live!
        @message_dialog = @message_dialog.dup.set_parent(parent)
        self
      end

      def show
        consume("AsyncMessageDialog#show")
        Future.__send__(:new, Native.async_message_dialog(settings))
      end

      def debug
        live!
        Native.async_message_dialog_debug(settings)
      end

      private def settings
        @message_dialog.__send__(:settings)
      end

      private def keep(settings)
        @message_dialog.__send__(:keep, settings)
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
