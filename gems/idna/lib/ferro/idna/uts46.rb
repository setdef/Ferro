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
    # SPDX-SnippetComment: the uts46 module's docs and verify_dns_length
    #   from idna 1.1.0 src/uts46.rs:9-21 and :456-486
    #++

    module Uts46
      def self.verify_dns_length(domain_name, allow_trailing_dot)
        Native.verify_dns_length(domain_name, allow_trailing_dot)
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end

require_relative "uts46/ascii_deny_list"
require_relative "uts46/hyphens"
require_relative "uts46/dns_length"
require_relative "uts46/error_policy"
require_relative "uts46/processing_success"
require_relative "uts46/processing_error"
require_relative "uts46/uts46"

module Ferro
  module Idna
    AsciiDenyList = Uts46::AsciiDenyList
  end
end
