# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "ferro/notify_rust/ferro_notify_rust"

module Ferro
  module NotifyRust
    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: MIT OR Apache-2.0
    # SPDX-SnippetCopyrightText: 2017 Hendrik Sollich
    # SPDX-SnippetComment: ServerInformation and its field docs from
    #   notify-rust 4.19.0 src/lib.rs:246-257, src/xdg/mod.rs:549-562
    #++

    class ServerInformation < Data.define(:name, :vendor, :version, :spec_version)
      include ByIdentity

      def debug
        Native.server_information_debug(name, vendor, version, spec_version)
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
