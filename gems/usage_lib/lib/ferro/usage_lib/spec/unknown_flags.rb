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
    # SPDX-SnippetComment: UnknownFlags, usage-lib 7.4.1 src/spec/unknown_flags.rs:1-50
    #++

    class UnknownFlags
      extend Model::FieldlessEnum
      include Model::Variant

      variants :Value, :Error

      def self.default
        _ = native_default
      end

      def self.from_str(text)
        _ = native_from_str(text)
      end

      def to_s
        native(:to_s)
      end

      def as_str
        native(:as_str)
      end
    end

    class Spec
      module UnknownFlags
        UnknownFlags = UsageLib::UnknownFlags
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
