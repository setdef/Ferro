# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

module Ferro
  module Idna
    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: MIT OR Apache-2.0
    # SPDX-SnippetCopyrightText: 2013-2025 The rust-url developers
    # SPDX-SnippetComment: the punycode module and its functions' docs from
    #   idna 1.1.0 src/punycode.rs:9-14, :42-70, :318-345
    #++

    module Punycode
      def self.decode_to_string(input)
        Native.punycode_decode_to_string(input)
      end

      def self.decode(input)
        Native.punycode_decode(input)
      end

      def self.encode_str(input)
        Native.punycode_encode_str(input)
      end

      def self.encode(input)
        Native.punycode_encode(input)
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
