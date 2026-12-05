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
    # SPDX-SnippetComment: KdlNodeFormat and its field docs from kdl 6.7.1
    #   src/node.rs:881-900
    #++

    class KdlNodeFormat < Data.define(
      :leading, :before_ty_name, :after_ty_name, :after_ty, :before_children, :before_terminator, :terminator, :trailing
    )
      def initialize(**fields)
        super(**Arguments.texts(fields))
      end

      def self.default
        new("", "", "", "", "", "", "", "")
      end

      def debug
        Native.node_format_debug(
          [leading, before_ty_name, after_ty_name, after_ty, before_children, before_terminator, terminator, trailing]
        )
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
