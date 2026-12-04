# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: Apache-2.0
#++

module Ferro
  module Kdl
    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: Apache-2.0
    # SPDX-SnippetCopyrightText: 2020 Kat Marchán
    # SPDX-SnippetComment: KdlDiagnostic, its field docs, and its Display
    #   text from kdl 6.7.1 src/error.rs:64-96
    #++

    class KdlDiagnostic < Data.define(:input, :span, :message, :label, :help, :severity)
      include HashByIdentity

      def to_s
        message || "Unexpected error"
      end

      def debug
        Native.diagnostic_debug(Arguments.diagnostic_fields(self))
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
