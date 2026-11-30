# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "ferro/notify_rust/ferro_notify_rust"
require_relative "builder"

# notify-rust compiles this only for Windows (src/notification.rs:207-212).
return unless Ferro::NotifyRust.const_get(:PLATFORM) == :windows

module Ferro
  module NotifyRust
    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: MIT OR Apache-2.0
    # SPDX-SnippetCopyrightText: 2017 Hendrik Sollich
    # SPDX-SnippetComment: Notification::app_id from notify-rust 4.19.0
    #   src/notification.rs:207-212 and the toast it reaches,
    #   src/windows.rs:76-79
    #++

    module Builder
      def app_id(app_id)
        __send__(:native_app_id, app_id)
        self
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
