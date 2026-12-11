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
    # SPDX-SnippetComment: UrlPattern and its documentation from urlpattern
    #   0.6.0 src/lib.rs:258-545
    #++

    class UrlPattern < Data.define(:protocol, :username, :password, :hostname, :port, :pathname, :search, :hash)
      include ByIdentity

      def hash
        # The crate's `hash` field is a member; Ruby's `hash` stays Ruby's.
        Kernel.instance_method(:hash).bind_call(self)
      end

      class << self
        def protocol(pattern)
          pattern_string_of(:protocol, pattern)
        end

        def username(pattern)
          pattern_string_of(:username, pattern)
        end

        def password(pattern)
          pattern_string_of(:password, pattern)
        end

        def hostname(pattern)
          pattern_string_of(:hostname, pattern)
        end

        def port(pattern)
          pattern_string_of(:port, pattern)
        end

        def pathname(pattern)
          pattern_string_of(:pathname, pattern)
        end

        def search(pattern)
          pattern_string_of(:search, pattern)
        end

        def hash(*pattern)
          # With no argument, `hash` stays Ruby's.
          return super() if pattern.empty?

          pattern_string_of(:hash, pattern.fetch(0), pattern.size)
        end

        def pattern_string_of(name, pattern, given = 1)
          raise ArgumentError, "wrong number of arguments (given #{given}, expected 0..1)" unless given == 1

          pattern.to_h.fetch(name).pattern_string
        end
        private :pattern_string_of
      end

      def self.parse(init, options = UrlPatternOptions.default, regexp: String)
        raise TypeError, "wrong argument type #{init.class} (expected #{UrlPatternInit})" unless init.is_a?(UrlPatternInit)
        raise TypeError, "wrong argument type #{options.class} (expected #{UrlPatternOptions})" unless options.is_a?(UrlPatternOptions)

        native, components = Native.parse(Arguments.regexp_class(_ = regexp), init.__send__(:to_native), (_ = options.regex_syntax).__send__(:to_native), options.ignore_case)
        found = components.map { |parts| Component.__send__(:from_native, parts) }
        new(native:, protocol: found.fetch(0), username: found.fetch(1), password: found.fetch(2), hostname: found.fetch(3), # steep:ignore UnexpectedKeywordArgument
          port: found.fetch(4), pathname: found.fetch(5), search: found.fetch(6), hash: found.fetch(7))
      end

      def initialize(protocol:, username:, password:, hostname:, port:, pathname:, search:, hash:, native: nil) # steep:ignore MethodParameterMismatch
        parts = [protocol, username, password, hostname, port, pathname, search, hash]
        parts.each do |value|
          raise TypeError, "wrong argument type #{value.class} (expected #{Component})" unless value.is_a?(Component)
        end
        @native = native || Native.pattern_from(regexp_kind(parts), parts.map { |part| part.__send__(:to_native) })
        super(protocol:, username:, password:, hostname:, port:, pathname:, search:, hash:) # steep:ignore UnexpectedKeywordArgument
      end

      def has_regexp_groups
        to_h.each_value.any?(&:has_regexp_group)
      end

      def test(input)
        @native.test((_ = checked(input)).__send__(:to_native))
      end

      def exec(input)
        parts = @native.exec((_ = checked(input)).__send__(:to_native))
        parts && UrlPatternResult.__send__(:from_native, parts)
      end

      private def regexp_kind(parts)
        # A Rust struct literal infers R from its fields, so the components'
        # regular expressions give it; one of another type raises TypeError
        # in the native layer, as Rust refuses it when it compiles.
        held = parts.flat_map do |part|
          inner = part.matcher.inner
          [part.to_h.fetch(:regexp), (inner.to_h.fetch(:regexp) if inner.is_a?(InnerMatcher::RegExp))]
        end
        classes = held.compact.map(&:class).uniq
        if classes.empty? || classes == [String] then "Regex"
        elsif classes.all? { |klass| klass <= Quirks::EcmaRegexp } then "EcmaRegexp"
        elsif classes.one? && !classes.include?(String) then "Caller"
        else raise TypeError, "components of more than one regular expression type: #{classes.join(', ')}"
        end
      end

      private def checked(input)
        case input
        when UrlPatternMatchInput then input
        else raise TypeError, "wrong argument type #{input.class} (expected #{UrlPatternMatchInput})"
        end
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
