# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT
#++

module Ferro
  module Usage
    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: MIT
    # SPDX-SnippetCopyrightText: 2025 Jeff Dickey
    # SPDX-SnippetComment: SpecAdmonition and SpecAdmonitionKind, usage-lib 7.4.1 src/spec/admonition.rs:4-32
    #++

    # A note or a warning in a flag's or an argument's help. Mirrors usage's
    # +SpecAdmonition+ (<tt>src/spec/admonition.rs:11-32</tt>).
    class SpecAdmonition < Data.define(:kind, :text)
      # A note with +text+. Mirrors <tt>SpecAdmonition::note</tt>.
      #
      # [text] String.
      def self.note(text)
        new(SpecAdmonitionKind::Note, Arguments.string(text))
      end

      # A warning with +text+. Mirrors <tt>SpecAdmonition::warning</tt>.
      #
      # [text] String.
      def self.warning(text)
        new(SpecAdmonitionKind::Warning, Arguments.string(text))
      end

      # usage's derived +Debug+ text, formatted by Rust.
      def debug
        Native.data_debug("SpecAdmonition", [kind.name, text])
      end
    end

    # Whether an admonition is a Note or a Warning. Mirrors usage's
    # +SpecAdmonitionKind+ (<tt>src/spec/admonition.rs:4-9</tt>).
    class SpecAdmonitionKind
      extend Model::FieldlessEnum
      include Model::Variant

      variants :Note, :Warning
    end

    class Spec
      # Rust's module <tt>usage::spec::admonition</tt>.
      module Admonition
        # The same class as Ferro::Usage::SpecAdmonition.
        SpecAdmonition = Usage::SpecAdmonition

        # The same class as Ferro::Usage::SpecAdmonitionKind.
        SpecAdmonitionKind = Usage::SpecAdmonitionKind
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
