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
    # SPDX-SnippetComment: UrlQuery and its docs from url 2.5.9
    #   src/lib.rs:3193-3230
    #++

    class UrlQuery
      private_class_method :new

      def initialize(url) # :nodoc:
        @url = url
        @no_clone = Native.no_clone
        freeze
      end

      private attr_reader :url # :nodoc:

      private def form_urlencoded_serialize(operation, encodings)
        url.__send__(:writable!)
        Native.url_query_pairs_mut(Arguments.native(url), operation, encodings)
      end

      private def finish
        url
      end

      private def initialize_copy(_source)
        raise TypeError, "can't copy #{self.class}: url's UrlQuery is not Clone"
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
