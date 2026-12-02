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
    # SPDX-SnippetComment: SpecChoices, SpecChoice, and SpecChoiceAlias, usage-lib 7.5.0 src/spec/choices.rs:10-270
    #++

    class SpecChoices
      include Model::Owned
      private_class_method :allocate

      def matches(value)
        Native.choices_matches(self, Arguments.string(value))
      end

      def values_from_run(env)
        Arguments.settle(Native.choices_run_values(self, env && Arguments.env(env), false))
      end

      def resolved_values(env)
        Arguments.settle(Native.choices_run_values(self, env && Arguments.env(env), true))
      end
    end

    class SpecChoice < Data.define(:value, :help, :hide, :aliases)
      include Model::HashByIdentity

      def self.default
        new("", nil, false, [])
      end

      def debug
        Native.data_debug("SpecChoice", [value, help, hide, aliases.map { |each| [each.value, each.hide] }])
      end
    end

    class SpecChoiceAlias < Data.define(:value, :hide)
      include Model::HashByIdentity

      def self.default
        new("", false)
      end

      def debug
        Native.data_debug("SpecChoiceAlias", [value, hide])
      end
    end

    class Spec
      module Choices
        SpecChoices = UsageLib::SpecChoices

        SpecChoice = UsageLib::SpecChoice

        SpecChoiceAlias = UsageLib::SpecChoiceAlias
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
