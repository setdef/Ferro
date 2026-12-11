# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

module Ferro
  module UsageLib
    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: MIT
    # SPDX-SnippetCopyrightText: 2025 Jeff Dickey
    # SPDX-SnippetComment: SpecMount, usage-lib 7.6.0 src/spec/mount.rs:10-100
    #++

    class SpecMount
      include Model::Owned
      private_class_method :allocate
    end

    class Spec
      module Mount
        SpecMount = UsageLib::SpecMount
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
