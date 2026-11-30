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
    # SPDX-SnippetComment: SpecGroup, usage-lib 7.4.1 src/spec/group.rs:29-160
    #++

    class SpecGroup
      include Model::Owned
      private_class_method :allocate
    end

    class Spec
      module Group
        SpecGroup = UsageLib::SpecGroup
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
