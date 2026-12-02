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
    # SPDX-SnippetComment: SpecComplete, usage-lib 7.5.0 src/spec/complete.rs:9-56
    #++

    class SpecComplete
      include Model::Owned
      private_class_method :allocate
    end

    class Spec
      module Complete
        SpecComplete = UsageLib::SpecComplete
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
