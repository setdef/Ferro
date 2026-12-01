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
      # SPDX-SnippetComment: Hyphens, its variants, and their docs from
      #   idna 1.1.0 src/uts46.rs:354-376
      #++

      class Hyphens
        private_class_method :new

        def initialize(name) # :nodoc:
          @name = name
          freeze
        end

        def to_i
          Native.variant_to_i(:Hyphens, @name)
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
          when "Allow" then Allow
          when "CheckFirstLast" then CheckFirstLast
          when "Check" then Check
          else raise ArgumentError, "no Hyphens variant #{name}"
          end
        end

        private attr_reader :name # :nodoc:

        Allow = new(:Allow)

        CheckFirstLast = new(:CheckFirstLast)

        Check = new(:Check)
      end

      #--
      # SPDX-SnippetEnd
      #++
    end
  end
end
