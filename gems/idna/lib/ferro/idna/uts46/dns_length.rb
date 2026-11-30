# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

module Ferro
  module Idna
    module Uts46
      #--
      # SPDX-SnippetBegin
      # SPDX-License-Identifier: MIT OR Apache-2.0
      # SPDX-SnippetCopyrightText: 2013-2025 The rust-url developers
      # SPDX-SnippetComment: DnsLength, its variants, and their docs from
      #   idna 1.1.0 src/uts46.rs:378-389
      #++

      class DnsLength
        private_class_method :new

        def initialize(name) # :nodoc:
          @name = name
          freeze
        end

        def dup
          self
        end

        def clone(freeze: true)
          raise ArgumentError, "can't unfreeze #{self.class}" if freeze == false

          self
        end

        private attr_reader :name # :nodoc:

        Ignore = new(:Ignore)

        VerifyAllowRootDot = new(:VerifyAllowRootDot)

        Verify = new(:Verify)
      end

      #--
      # SPDX-SnippetEnd
      #++
    end
  end
end
