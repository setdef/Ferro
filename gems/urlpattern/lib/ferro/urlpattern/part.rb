# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

module Ferro
  module Urlpattern
    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: MIT
    # SPDX-SnippetCopyrightText: 2018-2021 the Deno authors
    # SPDX-SnippetComment: Part and its documentation from urlpattern 0.6.0
    #   src/parser.rs:154-176
    #++

    class Part < Data.define(:kind, :value, :modifier, :name, :prefix, :suffix)
      include ByIdentity

      def self.from_native(parts)
        kind, value, modifier, name, prefix, suffix = parts
        new(kind: PartType.const_get(kind, false), value:, modifier: PartModifier.const_get(modifier, false), name:, prefix:, suffix:)
      end
      private_class_method :from_native

      def initialize(kind:, value:, modifier:, name:, prefix:, suffix:) # steep:ignore MethodParameterMismatch
        raise TypeError, "wrong argument type #{kind.class} (expected #{PartType})" unless kind.is_a?(PartType)
        raise TypeError, "wrong argument type #{modifier.class} (expected #{PartModifier})" unless modifier.is_a?(PartModifier)

        fields = {
          kind:,
          value: Arguments.text!(value),
          modifier:,
          name: Arguments.text!(name),
          prefix: Arguments.text!(prefix),
          suffix: Arguments.text!(suffix),
        }
        super(**fields)
      end

      def debug
        Native.part_debug(to_native)
      end

      private def to_native
        [kind.debug, value, modifier.debug, name, prefix, suffix]
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
