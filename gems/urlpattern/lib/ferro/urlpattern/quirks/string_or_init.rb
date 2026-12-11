# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

module Ferro
  module Urlpattern
    module Quirks
      #--
      # SPDX-SnippetBegin
      # SPDX-License-Identifier: MIT
      # SPDX-SnippetCopyrightText: 2018-2021 the Deno authors
      # SPDX-SnippetComment: quirks::StringOrInit from urlpattern 0.6.0
      #   src/quirks.rs:37-43
      #++

      module StringOrInit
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

        class String
          include StringOrInit

          def initialize(text)
            @fields = [Arguments.text!(text)].freeze
            freeze
          end

          private def to_native
            ["String", (_ = @fields.first)]
          end
        end

        class Init
          include StringOrInit

          def initialize(init)
            raise TypeError, "wrong argument type #{init.class} (expected #{UrlPatternInit})" unless init.is_a?(UrlPatternInit)

            @fields = [init].freeze
            freeze
          end

          private def to_native
            ["Init", @fields.first.__send__(:to_native)]
          end
        end

        def debug
          Native.quirks_string_or_init_debug((_ = self).__send__(:to_native))
        end

        def self.from_native(parts)
          # Inside StringOrInit, String is the crate's variant, which
          # hides Ruby's class.
          case parts
          in ["String", text] then self::String.new(text)
          in ["Init", init] then Init.new(UrlPatternInit.__send__(:from_native, init))
          end
        end
        private_class_method :from_native

        def self.checked(input)
          return input if input.is_a?(StringOrInit)

          raise TypeError, "wrong argument type #{input.class} (expected #{self})"
        end
        private_class_method :checked
      end

      #--
      # SPDX-SnippetEnd
      #++
    end
  end
end
