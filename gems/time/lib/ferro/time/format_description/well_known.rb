# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

module Ferro
  module Time
    module FormatDescription
      #--
      # SPDX-SnippetBegin
      # SPDX-License-Identifier: MIT OR Apache-2.0
      # SPDX-SnippetCopyrightText: Jacob Pratt et al.
      # SPDX-SnippetComment: the well-known formats and their docs from time
      #   0.3.55 src/format_description/well_known/rfc2822.rs and rfc3339.rs
      #++

      module WellKnown
        class Rfc2822
          private_class_method :new

          def self.debug
            Native.well_known_debug(:Rfc2822)
          end

          def self.dup
            self
          end

          def self.clone(freeze: true)
            raise ArgumentError, "can't unfreeze #{name}" if freeze == false

            self
          end
        end

        class Rfc3339
          private_class_method :new

          def self.debug
            Native.well_known_debug(:Rfc3339)
          end

          def self.dup
            self
          end

          def self.clone(freeze: true)
            raise ArgumentError, "can't unfreeze #{name}" if freeze == false

            self
          end
        end
      end

      #--
      # SPDX-SnippetEnd
      #++
    end
  end
end
