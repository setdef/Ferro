# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT
#++

module Ferro
  module UsageLib
    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: MIT
    # SPDX-SnippetCopyrightText: 2025 Jeff Dickey
    # SPDX-SnippetComment: usage-lib 7.5.0's sh, src/sh.rs:1-158
    #++

    module Sh
      def self.sh(script)
        Arguments.settle(Native.sh_with_env(Arguments.string(script), nil))
      end

      def self.sh_with_env(script, env)
        Arguments.settle(Native.sh_with_env(Arguments.string(script), env && Arguments.env(env)))
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
