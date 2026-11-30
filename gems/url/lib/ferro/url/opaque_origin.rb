# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

module Ferro
  module Url
    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: MIT OR Apache-2.0
    # SPDX-SnippetCopyrightText: 2013-2025 The rust-url developers
    # SPDX-SnippetComment: OpaqueOrigin and its docs from url 2.5.9
    #   src/origin.rs:115-117
    #++

    # Opaque identifier for URLs that have file or other schemes.
    #
    # Two URLs with an opaque origin are never same-origin, even when they
    # are the same string, so the identifier cannot be the URL. The
    # {the url crate}[rdoc-ref:Ferro::Url@The+url+crate] hands out a fresh number each time
    # instead, from a counter the whole process shares, and an opaque
    # origin is equal only to itself and its copies.
    #
    # You get one from Origin.new_opaque or Url#origin, inside an
    # Origin::Opaque; there is no other constructor, as the crate keeps
    # the number private. Two compare equal, and hash alike, only when
    # they hold the same number, as the crate's equality (+Eq+) and hashing
    # (+Hash+) say. One you get is frozen and shareable between Ractors.
    #
    # Mirrors the crate's +OpaqueOrigin+ ({src/origin.rs:115-117}[https://docs.rs/crate/url/2.5.9/source/src/origin.rs#115-117]).
    #
    # === Example
    #
    #   a = Ferro::Url::Origin.new_opaque.value
    #   a == a.dup # => true
    #   a == Ferro::Url::Origin.new_opaque.value # => false
    class OpaqueOrigin
      private_class_method :new

      # Holds +native+, the crate's value, and freezes both.
      #
      # [native] The native opaque origin.
      def initialize(native)
        @native = native.freeze
        freeze
      end

      # Whether +other+ is the same opaque origin, by the crate's +Eq+.
      #
      # [other] Object.
      #
      # === Example
      #
      #   origin = Ferro::Url::Origin.new_opaque.value
      #   origin == origin # => true
      def ==(other)
        other.is_a?(OpaqueOrigin) && Native.opaque_origin_eq(@native, other.__send__(:native))
      end

      alias eql? ==

      # The hash of the crate's +Hash+, so equal origins hash alike and an
      # opaque origin can key a Hash.
      #
      # === Example
      #
      #   sandbox = Ferro::Url::Origin.new_opaque.value
      #   storage = { sandbox => "frame data" }
      #   storage[sandbox.dup] # => "frame data"
      #   storage[Ferro::Url::Origin.new_opaque.value] # => nil
      def hash
        [OpaqueOrigin, Native.opaque_origin_hash(@native)].hash
      end

      # The crate's +Debug+ text: what Rust's <tt>{:?}</tt> formatting
      # prints, formatted by Rust, such as <tt>OpaqueOrigin(3)</tt>.
      # +inspect+ stays Ruby's. The number is the counter's value when
      # this origin was made, so it depends on how many opaque origins the
      # process made before, Url#origin's included: compare origins with
      # #==, never by this text. Mirrors the crate's
      # <tt>#[derive(Debug)]</tt> on +OpaqueOrigin+
      # ({src/origin.rs:116}[https://docs.rs/crate/url/2.5.9/source/src/origin.rs#116]).
      #
      # === Example
      #
      #   Ferro::Url::Origin.new_opaque.value.debug.match?(/\AOpaqueOrigin\(\d+\)\z/) # => true
      def debug
        Native.opaque_origin_debug(@native)
      end

      # The native opaque origin, for the native layer.
      private attr_reader :native
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
