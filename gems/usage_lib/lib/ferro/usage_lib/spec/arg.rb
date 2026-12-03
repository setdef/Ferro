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
    # SPDX-SnippetComment: SpecArg and its companions, usage-lib 7.5.0 src/spec/arg.rs:16-1183
    #++

    class SpecArg
      include Model::Owned
      private_class_method :new, :allocate

      def self.from_str(text)
        _ = Arguments.settle(Native.arg_from_str(self, Arguments.string(text)))
      end

      def self.from(text)
        _ = Native.arg_from(self, Arguments.string(text))
      end

      def env_names
        Native.arg_env_names(self).each
      end
    end

    class SpecRequiredIfEq < Data.define(:selector, :value)
      include Model::HashByIdentity

      def debug
        Native.data_debug("SpecRequiredIfEq", [selector, value])
      end
    end

    class SpecDoubleDashChoices
      extend Model::FieldlessEnum
      include Model::Variant

      variants :Automatic, :Optional, :Required, :Preserve

      def self.default
        _ = native_default
      end

      def self.from_str(text)
        _ = native_from_str(text)
      end

      def to_s
        native(:to_s)
      end
    end

    class Spec
      module Arg
        SpecArg = UsageLib::SpecArg

        SpecRequiredIfEq = UsageLib::SpecRequiredIfEq

        SpecDoubleDashChoices = UsageLib::SpecDoubleDashChoices
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
