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
    # SPDX-SnippetComment: UrlQuery and its docs from url 2.5.9
    #   src/lib.rs:3193-3230
    #++

    # Implementation detail of Url#query_pairs_mut. Typically not used
    # directly.
    #
    # A FormUrlencoded::Serializer writes pairs to a target. For a URL's
    # query, the target is this: it holds the Url, and each write changes
    # the URL's query while keeping its fragment after it. There is no
    # public constructor, as the url crate gives none.
    # FormUrlencoded::Serializer#finish returns the Url.
    #
    # It has no +debug+. The crate derives +Debug+ (Rust's developer
    # formatting) for it, but no caller outside the crate can reach one to
    # format, since the serializer keeps its target private: see
    # form_urlencoded's
    # {src/lib.rs:176-180}[https://docs.rs/crate/form_urlencoded/1.2.3/source/src/lib.rs#176-180]
    # and the crate's comment at
    # {src/lib.rs:3200-3208}[https://docs.rs/crate/url/2.5.9/source/src/lib.rs#3200-3208].
    #
    # Mirrors the crate's +UrlQuery+
    # ({src/lib.rs:3193-3230}[https://docs.rs/crate/url/2.5.9/source/src/lib.rs#3193-3230]).
    #
    # === Example
    #
    #   url = Ferro::Url::Url.parse("https://example.net/#top")
    #   url.query_pairs_mut.append_pair("q", "1").finish.equal?(url) # => true
    #   url.as_str # => "https://example.net/?q=1#top"
    class UrlQuery
      private_class_method :new

      # Holds +url+.
      #
      # [url] Url.
      def initialize(url)
        @url = url
        freeze
      end

      # The Url this target writes to, for the Serializer.
      private attr_reader :url
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
