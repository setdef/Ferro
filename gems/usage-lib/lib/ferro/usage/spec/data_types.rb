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
    # SPDX-SnippetComment: SpecDataTypes, usage-lib 7.4.1 src/spec/data_types.rs:1-26
    #++

    class Spec
      # Rust's module <tt>usage::spec::data_types</tt>.
      module DataTypes
        # The type of a config value: Null, the default, String, Integer,
        # Float, or Boolean. Mirrors usage's +SpecDataTypes+
        # (<tt>src/spec/data_types.rs:8-26</tt>).
        class SpecDataTypes
          extend Model::FieldlessEnum
          include Model::Variant

          variants :Null, :String, :Integer, :Float, :Boolean

          # The default, Null. Mirrors the derived +Default+.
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
        end
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
