# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

module Ferro
  module Url
    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: MIT OR Apache-2.0
    # SPDX-SnippetCopyrightText: 2013-2025 The rust-url developers
    # SPDX-SnippetComment: Url, its methods, their docs, and its trait impls
    #   from url 2.5.9 src/lib.rs:225-2871 and src/slicing.rs:13-39
    #++

    class Url
      include Comparable

      class << self
        def parse(input)
          Arguments.url(Native.url_parse(input), self)
        end

        def parse_with_params(input, iter)
          Arguments.enumerable(iter, "iter")
          url = parse(input)
          url.query_pairs_mut.extend_pairs(iter)
          url
        end

        def from_str(input)
          parse(input)
        end

        def try_from(input)
          parse(input)
        end

        def options
          ParseOptions.__send__(:new, nil, nil, nil)
        end

        def from_file_path(path)
          Arguments.url(Native.url_from_path(Arguments.path(path), false), self)
        end

        def from_directory_path(path)
          Arguments.url(Native.url_from_path(Arguments.path(path), true), self)
        end
      end

      # A Url is made by Url.parse and its siblings, never by Url.new.
      private_class_method :new

      def join(input)
        Arguments.url(Native.url_join(native, input))
      end

      def make_relative(url)
        Native.url_make_relative(native, Arguments.native(url))
      end

      def as_str
        Native.url_as_str(native)
      end

      def to_s
        as_str
      end

      private def form_urlencoded_as_ref_str
        as_str
      end

      def into_string
        warn "#{self.class}#into_string is deprecated; use #to_s", category: :deprecated, uplevel: 1
        text = as_str
        @consumed = true unless frozen?
        text
      end

      def debug
        Native.url_debug(native)
      end

      def origin
        Arguments.origin(Native.url_origin(native))
      end

      def scheme
        Native.url_str(native, :scheme)
      end

      def is_special
        Native.url_bool(native, :is_special)
      end

      def has_authority
        Native.url_bool(native, :has_authority)
      end

      def authority
        Native.url_str(native, :authority)
      end

      def cannot_be_a_base
        Native.url_bool(native, :cannot_be_a_base)
      end

      def username
        Native.url_str(native, :username)
      end

      def password
        Native.url_option_str(native, :password)
      end

      def has_host
        Native.url_bool(native, :has_host)
      end

      def host_str
        Native.url_option_str(native, :host_str)
      end

      def host
        parts = Native.url_host(native)
        parts && Arguments.host(parts)
      end

      def domain
        Native.url_option_str(native, :domain)
      end

      def port
        Native.url_port(native, false)
      end

      def port_or_known_default
        Native.url_port(native, true)
      end

      def socket_addrs(default_port_number = nil, &block)
        raise ArgumentError, "give a default_port_number or a block, not both" if default_port_number && block

        default_port_number ||= block
        raise ArgumentError, "give a default_port_number or a block" if default_port_number.nil?
        raise TypeError, "wrong argument type #{default_port_number.class} (expected a callable)" unless default_port_number.respond_to?(:call)

        copy = Native.url_clone(native)
        port = (default_port_number.call if Native.url_socket_addrs_asks_for_port(copy))
        Native.url_socket_addrs(copy, port).map do |ip, number, scope_id|
          Addrinfo.new(Socket.pack_sockaddr_in(number, scope_id.zero? ? ip : "#{ip}%#{scope_id}"))
        end
      end

      def path
        Native.url_str(native, :path)
      end

      def path_segments
        Native.url_path_segments(native)&.each
      end

      def query
        Native.url_option_str(native, :query)
      end

      def query_pairs
        FormUrlencoded::Parse.__send__(:new, Native.url_query_pairs(native))
      end

      def fragment
        Native.url_option_str(native, :fragment)
      end

      def set_fragment(fragment)
        writable!
        Native.url_set_option_str(native, :set_fragment, fragment)
      end

      def set_query(query)
        writable!
        Native.url_set_option_str(native, :set_query, query)
      end

      def query_pairs_mut
        writable!
        Native.url_query_pairs_mut(native, [:none], nil)
        serializer = _ = FormUrlencoded::Serializer.new(_ = UrlQuery.__send__(:new, self))
        return serializer unless block_given?

        begin
          yield serializer
        ensure
          serializer.__send__(:drop, "Url#query_pairs_mut's block")
        end
      end

      def set_path(path)
        writable!
        Native.url_set_path(native, path)
      end

      def path_segments_mut
        writable!
        Native.url_path_segments_mut(native, [:none])
        segments = PathSegmentsMut.__send__(:new, self)
        return segments unless block_given?

        begin
          yield segments
        ensure
          segments.__send__(:drop)
        end
      end

      def set_port(port)
        writable!
        Native.url_set_port(native, port)
      end

      def set_host(host)
        writable!
        Native.url_set_host(native, host)
      end

      def set_ip_host(address)
        writable!
        raise TypeError, "wrong argument type #{address.class} (expected IPAddr)" unless address.is_a?(IPAddr)

        Native.url_set_ip_host(native, address.ipv4? ? 4 : 6, address.to_i)
      end

      def set_password(password)
        writable!
        Native.url_set_password(native, password)
      end

      def set_username(username)
        writable!
        Native.url_set_str(native, :set_username, username)
      end

      def set_scheme(scheme)
        writable!
        Native.url_set_str(native, :set_scheme, scheme)
      end

      def to_file_path
        Native.url_to_file_path(native)
      end

      def [](range)
        raise TypeError, "wrong argument type #{range.class} (expected a Range of Positions)" unless range.is_a?(Range)

        first = range.begin
        last = range.end
        unless [first, last].all? { |position| position.nil? || position.is_a?(Position) }
          raise TypeError, "a Url slices by Position, not #{[first, last].reject(&:nil?).map(&:class).uniq.join(', ')}"
        end
        if last && !range.exclude_end?
          inclusive = first ? "RangeInclusive" : "RangeToInclusive"
          raise TypeError, "url has no Index<#{inclusive}<Position>>; use an exclusive range (...)"
        end

        Native.url_slice(native, first&.__send__(:name), last&.__send__(:name))
      end

      def ==(other)
        other.is_a?(Url) && as_str == other.as_str
      end

      alias eql? ==

      def <=>(other)
        as_str <=> other.as_str if other.is_a?(Url)
      end

      def max(other)
        Ordering.greater?(self, other, Url) ? self : other
      end

      def min(other)
        Ordering.greater?(self, other, Url) ? other : self
      end

      def hash
        [Url, as_str].hash
      end

      def freeze
        @native.freeze
        super
      end

      private def initialize_native(native)
        @native = native
      end

      private def initialize_copy(source)
        super
        @native = Native.url_clone(source.__send__(:native))
      end

      private def initialize_clone(source, freeze: nil)
        super
        @native.freeze if freeze || (freeze.nil? && source.frozen?)
      end

      private def native
        raise IOError, "#{self.class} consumed by Url#into_string" if @consumed

        @native
      end

      private def writable!
        raise FrozenError.new("can't modify frozen #{self.class}: #{inspect}", receiver: self) if frozen?
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
