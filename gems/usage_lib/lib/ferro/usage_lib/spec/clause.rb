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
    # SPDX-SnippetComment: SpecClause, usage-lib 7.5.0 src/spec/clause.rs:10-115
    #++

    class SpecClause
      include Model::Owned
      private_class_method :new, :allocate
    end

    class Spec
      module Clause
        SpecClause = UsageLib::SpecClause
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
