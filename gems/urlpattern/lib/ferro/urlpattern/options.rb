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
    # SPDX-SnippetComment: Options and its documentation from urlpattern
    #   0.6.0 src/parser.rs:30-122
    #++

    class Options < Data.define(:delimiter_code_point, :prefix_code_point, :regex_syntax, :ignore_case)
      include ByIdentity

      def self.default
        from_native(Native.options("default"))
      end

      def self.hostname
        from_native(Native.options("hostname"))
      end

      def self.pathname
        from_native(Native.options("pathname"))
      end

      def self.from_native(parts)
        delimiter_code_point, prefix_code_point, syntax, ignore_case = parts
        new(delimiter_code_point:, prefix_code_point:, regex_syntax: RegexSyntax.const_get(syntax), ignore_case:)
      end
      private_class_method :from_native

      def initialize(delimiter_code_point:, prefix_code_point:, regex_syntax:, ignore_case:) # steep:ignore MethodParameterMismatch
        raise TypeError, "wrong argument type #{regex_syntax.class} (expected #{RegexSyntax})" unless regex_syntax.is_a?(RegexSyntax)

        super(delimiter_code_point: Arguments.char(delimiter_code_point), prefix_code_point: Arguments.text!(prefix_code_point), regex_syntax:, ignore_case: Arguments.boolean(ignore_case)) # steep:ignore UnexpectedKeywordArgument
      end

      def escape_regexp_string(input)
        Native.escape_regexp_string(to_native, Arguments.text!(input))
      end

      def generate_segment_wildcard_regexp
        Native.generate_segment_wildcard_regexp(to_native)
      end

      def debug
        Native.parser_options_debug(to_native)
      end

      private def to_native
        [delimiter_code_point, prefix_code_point, (_ = regex_syntax).__send__(:to_native), ignore_case]
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
