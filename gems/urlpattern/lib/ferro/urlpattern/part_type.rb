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
    # SPDX-SnippetComment: PartType and its documentation from urlpattern
    #   0.6.0 src/parser.rs:124-131
    #++

    class PartType
      include NotClone

      private_class_method :new

      def initialize(name) # :nodoc:
        @name = name
        freeze
      end

      def debug
        (_ = @name.to_s)
      end

      FixedText = new(:FixedText)

      Regexp = new(:Regexp)

      SegmentWildcard = new(:SegmentWildcard)

      FullWildcard = new(:FullWildcard)
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
