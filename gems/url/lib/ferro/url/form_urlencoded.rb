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
    # SPDX-SnippetCopyrightText: 2013-2016 The rust-url developers
    # SPDX-SnippetComment: the form_urlencoded crate's docs and functions
    #   from form_urlencoded 1.2.3 src/lib.rs:9-172
    #++

    module FormUrlencoded
      def self.parse(input)
        Parse.__send__(:new, Native.form_parse(input))
      end

      def self.byte_serialize(input)
        ByteSerialize.__send__(:new, input)
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end

require_relative "form_urlencoded/parse"
require_relative "form_urlencoded/parse_into_owned"
require_relative "form_urlencoded/byte_serialize"
require_relative "form_urlencoded/serializer"
