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
    # SPDX-SnippetComment: SpecAdmonition and SpecAdmonitionKind, usage-lib 7.5.0 src/spec/admonition.rs:4-32
    #++

    class SpecAdmonition < Data.define(:kind, :text)
      include Model::HashByIdentity

      def self.note(text)
        new(SpecAdmonitionKind::Note, Arguments.string(text))
      end

      def self.warning(text)
        new(SpecAdmonitionKind::Warning, Arguments.string(text))
      end

      def debug
        Native.data_debug("SpecAdmonition", [kind.name, text])
      end
    end

    class SpecAdmonitionKind
      extend Model::FieldlessEnum
      include Model::Variant

      variants :Note, :Warning
    end

    class Spec
      module Admonition
        SpecAdmonition = UsageLib::SpecAdmonition

        SpecAdmonitionKind = UsageLib::SpecAdmonitionKind
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
