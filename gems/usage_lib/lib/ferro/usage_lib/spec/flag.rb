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
    # SPDX-SnippetComment: SpecFlag and its companions, usage-lib 7.5.0 src/spec/flag.rs:23-1660
    #++

    class SpecFlag
      include Model::Owned
      private_class_method :new, :allocate

      def self.from_str(text)
        _ = Arguments.settle(Native.flag_from_str(self, Arguments.string(text)))
      end

      def env_names
        Native.flag_env_names(self).each
      end
    end

    class SpecFlagAction
      extend Model::FieldlessEnum
      include Model::Variant

      variants :Set, :Help, :HelpShort, :HelpLong, :HelpAll, :Version

      def self.default
        _ = native_default
      end

      def as_str
        native(:as_str)
      end
    end

    class SpecRequiresIf < Data.define(:value, :requires)
      include Model::HashByIdentity

      def debug
        Native.data_debug("SpecRequiresIf", [value, requires])
      end
    end

    class SpecDefaultIf < Data.define(:selector, :when, :value)
      include Model::HashByIdentity

      def debug
        Native.data_debug("SpecDefaultIf", [selector, self.when, value])
      end
    end

    class Spec
      module Flag
        SpecFlag = UsageLib::SpecFlag

        SpecFlagAction = UsageLib::SpecFlagAction

        SpecRequiresIf = UsageLib::SpecRequiresIf

        SpecDefaultIf = UsageLib::SpecDefaultIf
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
