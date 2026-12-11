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
    # SPDX-SnippetComment: Matcher, InnerMatcher, and their documentation
    #   from urlpattern 0.6.0 src/matcher.rs:1-42
    #++

    module InnerMatcher
      class Literal < Data.define(:literal)
        include ByIdentity
        include InnerMatcher

        def initialize(literal:) # steep:ignore MethodParameterMismatch
          super(literal: Arguments.text!(literal)) # steep:ignore UnexpectedKeywordArgument
        end

        def debug
          Native.inner_matcher_debug(to_native)
        end

        private def to_native
          ["Literal", literal, nil]
        end
      end

      class SingleCapture < Data.define(:filter, :allow_empty)
        include ByIdentity
        include InnerMatcher

        def initialize(filter:, allow_empty:) # steep:ignore MethodParameterMismatch
          super(filter: Arguments.char(filter), allow_empty: Arguments.boolean(allow_empty)) # steep:ignore UnexpectedKeywordArgument
        end

        def debug
          Native.inner_matcher_debug(to_native)
        end

        private def to_native
          ["SingleCapture", filter, allow_empty]
        end
      end

      class RegExp < Data.define(:regexp)
        include ByIdentity
        include InnerMatcher
        include DebugOnRegex

        def initialize(regexp:) # steep:ignore MethodParameterMismatch
          super(regexp: Arguments.regexp(regexp)) # steep:ignore UnexpectedKeywordArgument
        end

        def regexp
          super || raise(Error::RegExp.new(nil))
        end

        def debug
          debug_when_regex { Native.inner_matcher_debug(to_native) }
        end

        private def regexps
          [to_h.fetch(:regexp)]
        end

        private def to_native
          ["RegExp", to_h.fetch(:regexp), nil]
        end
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

    class Matcher < Data.define(:prefix, :suffix, :inner, :ignore_case)
      include ByIdentity
      include DebugOnRegex

      def initialize(prefix:, suffix:, inner:, ignore_case:) # steep:ignore MethodParameterMismatch
        raise TypeError, "wrong argument type #{inner.class} (expected #{InnerMatcher})" unless inner.is_a?(InnerMatcher)

        super(prefix: Arguments.text!(prefix), suffix: Arguments.text!(suffix), inner:, ignore_case: Arguments.boolean(ignore_case)) # steep:ignore UnexpectedKeywordArgument
      end

      def self.from_native(parts)
        prefix, suffix, inner, ignore_case = parts
        new(prefix:, suffix:, inner: InnerMatcher.__send__(:from_native, inner), ignore_case:)
      end
      private_class_method :from_native

      def matches(input)
        Native.matcher_matches(regexp_kind, to_native, Arguments.text!(input))
      end

      def debug
        debug_when_regex { Native.matcher_debug(to_native) }
      end

      private def regexp_kind
        Arguments.regexp_kind(regexps)
      end

      private def regexps
        Arguments.inner_regexps(inner)
      end

      private def to_native
        [prefix, suffix, (_ = inner).__send__(:to_native), ignore_case]
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
