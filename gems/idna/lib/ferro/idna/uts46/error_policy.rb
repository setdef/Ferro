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
      # SPDX-SnippetComment: ErrorPolicy, its variants, and their docs from
      #   idna 1.1.0 src/uts46.rs:391-401
      #++

      class ErrorPolicy
        private_class_method :new

        def initialize(name) # :nodoc:
          @name = name
          freeze
        end

        def to_i
          Native.variant_to_i(:ErrorPolicy, @name)
        end

        def dup
          self
        end

        def clone(freeze: true)
          raise ArgumentError, "can't unfreeze #{self.class}" if freeze == false

          self
        end

        def _dump(_level)
          @name.to_s
        end

        def self._load(name)
          case name
          when "FailFast" then FailFast
          when "MarkErrors" then MarkErrors
          else raise ArgumentError, "no ErrorPolicy variant #{name}"
          end
        end

        private attr_reader :name # :nodoc:

        FailFast = new(:FailFast)

        MarkErrors = new(:MarkErrors)
      end

      #--
      # SPDX-SnippetEnd
      #++
    end
  end
end
