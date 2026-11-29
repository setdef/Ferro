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
    # SPDX-SnippetComment: SpecCommandEffect, usage-lib 7.4.1 src/spec/effect.rs:1-107
    #++

    # What a command, flag, or argument does to the world: Read, Write, or
    # Destructive, ordered from least to most dangerous, as usage derives
    # +Ord+. Mirrors usage's +SpecCommandEffect+
    # (<tt>src/spec/effect.rs:30-69</tt>).
    #
    # === Example
    #
    #  Ferro::Usage::SpecCommandEffect::Write > Ferro::Usage::SpecCommandEffect::Read # => true
    class SpecCommandEffect
      extend Model::FieldlessEnum
      include Model::Variant
      include Model::Ordered

      variants :Read, :Write, :Destructive

      # The variant whose word is +text+, such as <tt>"write"</tt>, or
      # Error::EnumParseError. Mirrors its +FromStr+.
      #
      # [text] String.
      def self.from_str(text)
        _ = native_from_str(text)
      end

      # The variant's word, such as <tt>"write"</tt>. Mirrors its +Display+.
      def to_s
        native(:to_s)
      end

      # The variant's word. Mirrors <tt>SpecCommandEffect::as_str</tt>
      # (<tt>src/spec/effect.rs:51-58</tt>).
      def as_str
        native(:as_str)
      end

      # How help names the effect. Mirrors <tt>SpecCommandEffect::label</tt>
      # (<tt>src/spec/effect.rs:60-68</tt>).
      def label
        native(:label)
      end
    end

    class Spec
      # Rust's module <tt>usage::spec::effect</tt>.
      module Effect
        # The same class as Ferro::Usage::SpecCommandEffect.
        SpecCommandEffect = Usage::SpecCommandEffect
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
