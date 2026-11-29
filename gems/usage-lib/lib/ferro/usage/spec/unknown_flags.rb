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
    # SPDX-SnippetComment: UnknownFlags, usage-lib 7.4.1 src/spec/unknown_flags.rs:1-50
    #++

    # What a parse does with a word that looks like a flag and names none:
    # offer it to the arguments as a Value, the default, or refuse it as an
    # Error. Mirrors usage's +UnknownFlags+
    # (<tt>src/spec/unknown_flags.rs:23-50</tt>).
    class UnknownFlags
      extend Model::FieldlessEnum
      include Model::Variant

      variants :Value, :Error

      # The default, Value. Mirrors the derived +Default+.
      def self.default
        _ = native_default
      end

      # The variant whose word is +text+, or Error::EnumParseError. Mirrors its
      # +FromStr+.
      #
      # [text] String.
      def self.from_str(text)
        _ = native_from_str(text)
      end

      # The variant's word. Mirrors its +Display+.
      def to_s
        native(:to_s)
      end

      # The variant's word. Mirrors <tt>UnknownFlags::as_str</tt>.
      def as_str
        native(:as_str)
      end
    end

    class Spec
      # Rust's module <tt>usage::spec::unknown_flags</tt>.
      module UnknownFlags
        # The same class as Ferro::Usage::UnknownFlags.
        UnknownFlags = Usage::UnknownFlags
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
