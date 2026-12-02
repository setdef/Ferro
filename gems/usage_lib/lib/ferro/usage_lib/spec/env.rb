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
    # SPDX-SnippetComment: SpecEnv, usage-lib 7.5.0 src/spec/env.rs:26-81
    #++

    class SpecEnv
      include Model::Owned
      private_class_method :allocate
    end

    class Spec
      module Env
        SpecEnv = UsageLib::SpecEnv
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
