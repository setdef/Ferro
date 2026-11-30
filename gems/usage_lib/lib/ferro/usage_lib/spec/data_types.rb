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
    # SPDX-SnippetComment: SpecDataTypes, usage-lib 7.4.1 src/spec/data_types.rs:1-26
    #++

    class Spec
      module DataTypes
        class SpecDataTypes
          extend Model::FieldlessEnum
          include Model::Variant

          variants :Null, :String, :Integer, :Float, :Boolean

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
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
