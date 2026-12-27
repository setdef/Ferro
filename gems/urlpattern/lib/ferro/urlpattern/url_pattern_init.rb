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
    # SPDX-SnippetComment: UrlPatternInit and its documentation from
    #   urlpattern 0.6.0 src/lib.rs:42-72
    #++

    class UrlPatternInit < Data.define(:protocol, :username, :password, :hostname, :port, :pathname, :search, :hash, :base_url)
      include HashByIdentity

      def hash
        # The crate's `hash` field is a member; Ruby's `hash` stays Ruby's.
        Kernel.instance_method(:hash).bind_call(self)
      end

      def self.default
        new(protocol: nil, username: nil, password: nil, hostname: nil, port: nil, pathname: nil, search: nil, hash: nil, base_url: nil)
      end

      def self.parse_constructor_string(regexp, pattern, base_url)
        base = Arguments.url(base_url)
        from_native(Native.parse_constructor_string(Arguments.regexp_class(_ = regexp), Arguments.text!(pattern), Arguments.native_url(base)))
      end

      def self.from_native(parts)
        protocol, username, password, hostname, port, pathname, search, hash, base = parts
        new(protocol:, username:, password:, hostname:, port:, pathname:, search:, hash:, base_url: Arguments.url_of(base))
      end
      private_class_method :from_native

      def initialize(protocol:, username:, password:, hostname:, port:, pathname:, search:, hash:, base_url:) # steep:ignore MethodParameterMismatch
        fields = {
protocol: Arguments.text(protocol),
username: Arguments.text(username),
password: Arguments.text(password),
hostname: Arguments.text(hostname),
port: Arguments.text(port),
pathname: Arguments.text(pathname),
search: Arguments.text(search),
hash: Arguments.text(hash),
base_url: Arguments.url(base_url),
}
        super(**fields)
      end

      def debug
        Native.init_debug(to_native)
      end

      private def to_native
        values = to_h
        [
          values[:protocol],
          values[:username],
          values[:password],
          values[:hostname],
          values[:port],
          values[:pathname],
          values[:search],
          values[:hash],
          Arguments.native_url(base_url),
]
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
