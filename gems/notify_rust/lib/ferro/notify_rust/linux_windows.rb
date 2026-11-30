# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "ferro/notify_rust/ferro_notify_rust"
require_relative "urgency"
require_relative "builder"
require_relative "notification_handle"

# notify-rust compiles these for its XDG platforms and Windows, not for
# macOS without preview-macos-un (src/notification.rs:415, :439; the
# handle's Deref at src/xdg/mod.rs:330-354 and src/windows.rs:146-158).
return if Ferro::NotifyRust.const_get(:PLATFORM) == :macos

module Ferro
  module NotifyRust
    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: MIT OR Apache-2.0
    # SPDX-SnippetCopyrightText: 2017 Hendrik Sollich
    # SPDX-SnippetComment: Notification::urgency and its documentation from
    #   notify-rust 4.19.0 src/notification.rs:395-443
    #++

    module Builder
      def urgency(urgency)
        raise TypeError, "no implicit conversion of #{urgency.class} into Ferro::NotifyRust::Urgency" unless urgency.is_a?(Urgency)

        __send__(:native_urgency, urgency.__send__(:to_native))
        self
      end
    end

    class NotificationHandle
      include Builder
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
