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
    # SPDX-SnippetComment: PartModifier and its documentation from
    #   urlpattern 0.6.0 src/parser.rs:133-152
    #++

    class PartModifier
      include NotClone

      private_class_method :new

      def initialize(name) # :nodoc:
        @name = name
        freeze
      end

      def to_s
        Native.part_modifier_display(@name.to_s)
      end

      def debug
        (_ = @name.to_s)
      end

      None = new(:None)

      Optional = new(:Optional)

      ZeroOrMore = new(:ZeroOrMore)

      OneOrMore = new(:OneOrMore)
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
