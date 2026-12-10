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
    # SPDX-SnippetComment: UrlPatternMatchInput from urlpattern 0.6.0
    #   src/lib.rs:301-305
    #++

    module UrlPatternMatchInput
      include HashByIdentity

      def deconstruct
        @fields
      end

      def to_a
        deconstruct
      end

      def ==(other)
        other.instance_of?(self.class) && (_ = other).deconstruct == deconstruct
      end

      class Init
        include UrlPatternMatchInput

        def initialize(init)
          raise TypeError, "wrong argument type #{init.class} (expected #{UrlPatternInit})" unless init.is_a?(UrlPatternInit)

          @fields = [init].freeze
          freeze
        end

        private def to_native
          ["Init", @fields.first.__send__(:to_native)]
        end
      end

      class Url
        include UrlPatternMatchInput

        def initialize(url)
          @fields = [Arguments.url(url) || raise(TypeError, "wrong argument type NilClass (expected Ferro::Url::Url)")].freeze
          freeze
        end

        private def to_native
          ["Url", @fields.first.to_s]
        end
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
