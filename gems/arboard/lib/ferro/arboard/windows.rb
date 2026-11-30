# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "ferro/arboard/ferro_arboard"
require_relative "set"

# arboard compiles this only for Windows (src/lib.rs:30-31), and the native
# extension reports which platform it was built for.
return unless Ferro::Arboard.const_get(:PLATFORM) == :windows

module Ferro
  module Arboard
    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: Apache-2.0 OR MIT
    # SPDX-SnippetCopyrightText: 2022 The Arboard contributors
    # SPDX-SnippetComment: SetExtWindows and its docs from arboard 3.7.0
    #   src/platform/windows.rs:845-880
    #++

    module SetExtWindows
      def exclude_from_monitoring
        live!
        @exclude_from_monitoring = true
        self
      end

      def exclude_from_cloud
        live!
        @exclude_from_cloud = true
        self
      end

      def exclude_from_history
        live!
        @exclude_from_history = true
        self
      end
    end

    class Set
      include SetExtWindows
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
