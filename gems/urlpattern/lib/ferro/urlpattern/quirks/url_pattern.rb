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
      # SPDX-SnippetComment: quirks::UrlPattern from urlpattern 0.6.0
      #   src/quirks.rs:83-95
      #++

      class UrlPattern < Data.define(:protocol, :username, :password, :hostname, :port, :pathname, :search, :hash, :has_regexp_groups)
        include HashByIdentity

        def hash
          # The crate's `hash` field is a member; Ruby's `hash` stays Ruby's.
          Kernel.instance_method(:hash).bind_call(self)
        end

        def self.from_native(parts)
          found = parts.take(8).map { |component| UrlPatternComponent.__send__(:from_native, component) }
          new(protocol: found.fetch(0), username: found.fetch(1), password: found.fetch(2), hostname: found.fetch(3),
            port: found.fetch(4), pathname: found.fetch(5), search: found.fetch(6), hash: found.fetch(7), has_regexp_groups: parts.fetch(8))
        end
        private_class_method :from_native

        def initialize(protocol:, username:, password:, hostname:, port:, pathname:, search:, hash:, has_regexp_groups:) # steep:ignore MethodParameterMismatch
          [protocol, username, password, hostname, port, pathname, search, hash].each do |value|
            raise TypeError, "wrong argument type #{value.class} (expected #{UrlPatternComponent})" unless value.is_a?(UrlPatternComponent)
          end
          super(protocol:, username:, password:, hostname:, port:, pathname:, search:, hash:, has_regexp_groups: Arguments.boolean(has_regexp_groups)) # steep:ignore UnexpectedKeywordArgument
        end

        def debug
          Native.quirks_pattern_debug(to_native)
        end

        private def to_native
          components = to_h.each_value.take(8).map { |component| (_ = component).__send__(:to_native) }
          (_ = [*components, has_regexp_groups])
        end
      end

      #--
      # SPDX-SnippetEnd
      #++
    end
  end
end
