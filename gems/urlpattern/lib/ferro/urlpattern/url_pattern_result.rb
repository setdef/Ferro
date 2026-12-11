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
    # SPDX-SnippetComment: UrlPatternResult, UrlPatternComponentResult, and
    #   their documentation from urlpattern 0.6.0 src/lib.rs:616-640
    #++

    class UrlPatternComponentResult < Data.define(:input, :groups)
      include HashByIdentity

      def initialize(input:, groups:) # steep:ignore MethodParameterMismatch
        hash = groups.to_hash.to_h { |name, value| [Arguments.text!(name), Arguments.text(value)] }.freeze
        super(input: Arguments.text!(input), groups: hash) # steep:ignore UnexpectedKeywordArgument
      end

      def debug
        Native.component_result_debug(to_native)
      end

      private def to_native
        [input, groups.to_a]
      end
    end

    class UrlPatternResult < Data.define(:protocol, :username, :password, :hostname, :port, :pathname, :search, :hash)
      include HashByIdentity

      def hash
        # The crate's `hash` field is a member; Ruby's `hash` stays Ruby's.
        Kernel.instance_method(:hash).bind_call(self)
      end

      def initialize(protocol:, username:, password:, hostname:, port:, pathname:, search:, hash:) # steep:ignore MethodParameterMismatch
        [protocol, username, password, hostname, port, pathname, search, hash].each do |value|
          raise TypeError, "wrong argument type #{value.class} (expected #{UrlPatternComponentResult})" unless value.is_a?(UrlPatternComponentResult)
        end
        super
      end

      def debug
        Native.result_debug(to_h.values.map { |component| (_ = component).__send__(:to_native) })
      end

      def self.from_native(parts)
        found = parts.map { |input, groups| UrlPatternComponentResult.new(input:, groups: groups.to_h) }
        new(protocol: found.fetch(0), username: found.fetch(1), password: found.fetch(2), hostname: found.fetch(3),
          port: found.fetch(4), pathname: found.fetch(5), search: found.fetch(6), hash: found.fetch(7))
      end
      private_class_method :from_native
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
