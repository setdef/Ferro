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
    # SPDX-SnippetComment: Origin, its variants, their docs, and its
    #   methods from url 2.5.9 src/origin.rs:40-113
    #++

    module Origin
      def self.new_opaque
        Arguments.origin(Native.origin_new_opaque)
      end

      def is_tuple
        is_a?(Tuple)
      end

      def ascii_serialization
        Native.origin_ascii_serialization(Arguments.origin_parts(self))
      end

      def unicode_serialization
        Native.origin_unicode_serialization(Arguments.origin_parts(self))
      end

      def debug
        Native.origin_debug(Arguments.origin_parts(self))
      end

      class Opaque < Data.define(:value)
        include Origin
      end

      class Tuple < Data.define(:scheme, :host, :port)
        include Origin
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
