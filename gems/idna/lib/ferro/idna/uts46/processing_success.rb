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
      # SPDX-SnippetComment: ProcessingSuccess, its variants, and their docs from
      #   idna 1.1.0 src/uts46.rs:403-419
      #++

      class ProcessingSuccess
        private_class_method :new

        def initialize(name) # :nodoc:
          @name = name
          freeze
        end

        def debug
          Native.processing_success_debug(@name)
        end

        def to_i
          Native.variant_to_i(:ProcessingSuccess, @name)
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
          when "Passthrough" then Passthrough
          when "WroteToSink" then WroteToSink
          else raise ArgumentError, "no ProcessingSuccess variant #{name}"
          end
        end

        private attr_reader :name # :nodoc:

        Passthrough = new(:Passthrough)

        WroteToSink = new(:WroteToSink)
      end

      #--
      # SPDX-SnippetEnd
      #++
    end
  end
end
