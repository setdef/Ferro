# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "ferro/notify_rust/ferro_notify_rust"
require_relative "linux"

# notify-rust compiles SPEC_VERSION only for its XDG platforms, and
# linux.rb autoloads this file only there.
return unless Ferro::NotifyRust.const_get(:PLATFORM) == :linux

module Ferro
  module NotifyRust
    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: MIT OR Apache-2.0
    # SPDX-SnippetCopyrightText: 2017 Hendrik Sollich
    # SPDX-SnippetComment: SPEC_VERSION and its documentation from
    #   notify-rust 4.19.0 src/lib.rs:237-244
    #++

    major, minor = Native.spec_version

    SPEC_VERSION = Version.__send__(:new, major, minor)

    #--
    # SPDX-SnippetEnd
    #++
  end
end
