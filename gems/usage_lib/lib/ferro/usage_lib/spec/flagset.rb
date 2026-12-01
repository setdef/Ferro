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
    # SPDX-SnippetComment: SpecFlagSet and SpecUse, usage-lib 7.4.1 src/spec/flagset.rs:49-100
    #++

    class SpecFlagSet
      include Model::Owned
      private_class_method :new, :allocate
    end

    class SpecUse
      include Model::Owned
      private_class_method :new, :allocate
    end

    class Spec
      module Flagset
        SpecFlagSet = UsageLib::SpecFlagSet

        SpecUse = UsageLib::SpecUse
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
