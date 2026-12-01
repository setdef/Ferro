# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require_relative "idna/version"
require "ferro/idna/ferro_idna"
require_relative "idna/error"
require_relative "idna/errors"
require_relative "idna/internal/arguments"
require_relative "idna/uts46"
require_relative "idna/punycode"
require_relative "idna/config"
require_relative "idna/idna"

module Ferro
  #--
  # SPDX-SnippetBegin
  # SPDX-License-Identifier: MIT OR Apache-2.0
  # SPDX-SnippetCopyrightText: 2013-2025 The rust-url developers
  # SPDX-SnippetComment: the crate overview and the crate-level functions'
  #   docs from idna 1.1.0 src/lib.rs:9-198
  #++

  module Idna
    private_constant :Native, :Arguments

    def self.domain_to_ascii_cow(domain, ascii_deny_list)
      Native.domain_to_ascii_cow(Arguments.bytes(domain), Arguments.deny_list(ascii_deny_list))
    end

    def self.domain_to_ascii_from_cow(domain, ascii_deny_list)
      Native.domain_to_ascii_from_cow(Arguments.bytes(domain), Arguments.deny_list(ascii_deny_list))
    end

    def self.domain_to_ascii(domain)
      Native.domain_to_ascii(domain)
    end

    def self.domain_to_ascii_strict(domain)
      Native.domain_to_ascii_strict(domain)
    end

    def self.domain_to_unicode(domain)
      Arguments.pair(Native.domain_to_unicode(domain))
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
