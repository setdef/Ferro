# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT
#++

module Ferro
  module UsageLib
    class Error
      class UsageErr
        #--
        # SPDX-SnippetBegin
        # SPDX-License-Identifier: MIT
        # SPDX-SnippetCopyrightText: 2025 Jeff Dickey
        # SPDX-SnippetComment: UsageErr::TeraError, from usage-lib 7.4.1
        #   src/error.rs:88-90
        #++

        class TeraError < UsageErr
          tuple_fields :none

          def initialize(error)
            build({ field0: error })
          end
        end

        #--
        # SPDX-SnippetEnd
        #++
      end
    end
  end
end
