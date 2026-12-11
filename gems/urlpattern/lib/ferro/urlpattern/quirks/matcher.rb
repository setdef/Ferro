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
      # SPDX-SnippetComment: quirks::Matcher, quirks::InnerMatcher, and their
      #   From impls from urlpattern 0.6.0 src/quirks.rs:121-176
      #++

      module InnerMatcher
        class Literal < Data.define(:literal)
          include HashByIdentity
          include InnerMatcher

          def initialize(literal:) # steep:ignore MethodParameterMismatch
            super(literal: Arguments.text!(literal)) # steep:ignore UnexpectedKeywordArgument
          end

          private def to_native
            ["Literal", literal, nil]
          end
        end

        class SingleCapture < Data.define(:filter, :allow_empty)
          include HashByIdentity
          include InnerMatcher

          def initialize(filter:, allow_empty:) # steep:ignore MethodParameterMismatch
            super(filter: Arguments.char(filter), allow_empty: Arguments.boolean(allow_empty)) # steep:ignore UnexpectedKeywordArgument
          end

          private def to_native
            ["SingleCapture", filter, allow_empty]
          end
        end

        class RegExp < Data.define(:regexp)
          include HashByIdentity
          include InnerMatcher

          def initialize(regexp:) # steep:ignore MethodParameterMismatch
            super(regexp: Arguments.text!(regexp)) # steep:ignore UnexpectedKeywordArgument
          end

          private def to_native
            ["RegExp", regexp, nil]
          end
        end

        def debug
          Native.quirks_inner_matcher_debug((_ = self).__send__(:to_native))
        end

        def self.from(inner)
          raise TypeError, "wrong argument type #{inner.class} (expected #{Urlpattern::InnerMatcher})" unless inner.is_a?(Urlpattern::InnerMatcher)

          kind = Arguments.regexp_kind(Arguments.inner_regexps(inner))
          from_native(Native.quirks_inner_matcher_from(kind, (_ = inner).__send__(:to_native)))
        end

        def self.from_native(parts)
          case parts
          in ["Literal", literal, nil] then Literal.new(literal:)
          in ["SingleCapture", filter, allow_empty] then SingleCapture.new(filter:, allow_empty:)
          in ["RegExp", regexp, nil] then RegExp.new(regexp:)
          end
        end
        private_class_method :from_native
      end

      class Matcher < Data.define(:prefix, :suffix, :inner)
        include HashByIdentity

        def self.from(matcher)
          raise TypeError, "wrong argument type #{matcher.class} (expected #{Urlpattern::Matcher})" unless matcher.is_a?(Urlpattern::Matcher)

          kind = Arguments.regexp_kind(Arguments.inner_regexps(matcher.inner))
          _ = from_native(Native.quirks_matcher_from(kind, matcher.__send__(:to_native)))
        end

        def self.from_native(parts)
          prefix, suffix, inner = parts
          new(prefix:, suffix:, inner: InnerMatcher.__send__(:from_native, inner))
        end
        private_class_method :from_native

        def initialize(prefix:, suffix:, inner:) # steep:ignore MethodParameterMismatch
          raise TypeError, "wrong argument type #{inner.class} (expected #{InnerMatcher})" unless inner.is_a?(InnerMatcher)

          super(prefix: Arguments.text!(prefix), suffix: Arguments.text!(suffix), inner:) # steep:ignore UnexpectedKeywordArgument
        end

        def debug
          Native.quirks_matcher_debug(to_native)
        end

        private def to_native
          [prefix, suffix, (_ = inner).__send__(:to_native)]
        end
      end

      #--
      # SPDX-SnippetEnd
      #++
    end
  end
end
