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
    # SPDX-SnippetComment: KdlDocumentFormat and its field docs from kdl
    #   6.7.1 src/document.rs:563-570
    #++

    class KdlDocumentFormat < Data.define(:leading, :trailing)
      def initialize(**fields)
        super(**Arguments.texts(fields))
      end

      def self.default
        new(leading: "", trailing: "")
      end

      def debug
        Native.document_format_debug(leading, trailing)
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
