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
    # SPDX-SnippetComment: SpecCommandEffect, usage-lib 7.6.0 src/spec/effect.rs:1-107
    #++

    class SpecCommandEffect
      extend Model::FieldlessEnum
      include Model::Variant
      include Model::Ordered

      variants :Read, :Write, :Destructive

      def self.from_str(text)
        _ = native_from_str(text)
      end

      def to_s
        native(:to_s)
      end

      def as_str
        native(:as_str)
      end

      def label
        native(:label)
      end

      def max(other)
        Ordering.greater?(self, other, SpecCommandEffect) ? self : other
      end

      def min(other)
        Ordering.greater?(self, other, SpecCommandEffect) ? other : self
      end
    end

    class Spec
      module Effect
        SpecCommandEffect = UsageLib::SpecCommandEffect
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
