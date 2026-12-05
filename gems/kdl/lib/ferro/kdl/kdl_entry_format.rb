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
    # SPDX-SnippetComment: KdlEntryFormat and its field docs from kdl 6.7.1
    #   src/entry.rs:477-501
    #++

    class KdlEntryFormat < Data.define(
      :value_repr, :leading, :trailing, :after_ty, :before_ty_name, :after_ty_name, :after_key, :after_eq,
      :autoformat_keep
    )
      def initialize(autoformat_keep:, **texts) # steep:ignore MethodParameterMismatch
        super(autoformat_keep: Arguments.boolean(autoformat_keep), **Arguments.texts(texts)) # steep:ignore UnexpectedKeywordArgument
      end

      def self.default
        new("", "", "", "", "", "", "", "", false)
      end

      def debug
        Native.entry_format_debug(
          [value_repr, leading, trailing, after_ty, before_ty_name, after_ty_name, after_key, after_eq],
          Arguments.boolean(autoformat_keep)
        )
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
