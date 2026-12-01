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
    # SPDX-SnippetComment: From<Url> for String from url 2.5.9 src/lib.rs:2801-2806
    #++

    module StringConversion
      refine String.singleton_class do
        def from(url)
          raise TypeError, "wrong argument type #{url.class} (expected #{Url})" unless url.is_a?(Url)

          url.__send__(:consume, "String.from")
        end
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
