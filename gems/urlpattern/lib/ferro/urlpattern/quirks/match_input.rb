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
      # SPDX-SnippetComment: quirks::MatchInput from urlpattern 0.6.0
      #   src/quirks.rs:287-297
      #++

      class MatchInput < Data.define(:protocol, :username, :password, :hostname, :port, :pathname, :search, :hash)
        include HashByIdentity

        def hash
          # The crate's `hash` field is a member; Ruby's `hash` stays Ruby's.
          Kernel.instance_method(:hash).bind_call(self)
        end

        def self.default
          new(protocol: "", username: "", password: "", hostname: "", port: "", pathname: "", search: "", hash: "")
        end

        def self.from_native(parts)
          protocol, username, password, hostname, port, pathname, search, hash = parts
          new(protocol:, username:, password:, hostname:, port:, pathname:, search:, hash:)
        end
        private_class_method :from_native

        def initialize(protocol:, username:, password:, hostname:, port:, pathname:, search:, hash:) # steep:ignore MethodParameterMismatch
          fields = {
            protocol: Arguments.text!(protocol),
            username: Arguments.text!(username),
            password: Arguments.text!(password),
            hostname: Arguments.text!(hostname),
            port: Arguments.text!(port),
            pathname: Arguments.text!(pathname),
            search: Arguments.text!(search),
            hash: Arguments.text!(hash),
          }
          super(**fields)
        end

        def debug
          Native.quirks_match_input_debug(to_native)
        end

        private def to_native
          values = to_h
          [
            values.fetch(:protocol),
            values.fetch(:username),
            values.fetch(:password),
            values.fetch(:hostname),
            values.fetch(:port),
            values.fetch(:pathname),
            values.fetch(:search),
            values.fetch(:hash),
          ]
        end
      end

      #--
      # SPDX-SnippetEnd
      #++
    end
  end
end
