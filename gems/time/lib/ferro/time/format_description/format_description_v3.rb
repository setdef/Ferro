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
      # SPDX-SnippetComment: FormatDescriptionV3 and its docs from time 0.3.55
      #   src/format_description/format_description_v3.rs:1-51
      #++

      class FormatDescriptionV3
        def to_owned
          self
        end

        def debug
          Native.format_description_debug(self)
        end

        def dup
          self
        end

        def clone(freeze: true)
          raise ArgumentError, "can't unfreeze Ferro::Time::FormatDescription::FormatDescriptionV3" if freeze == false

          self
        end
      end

      #--
      # SPDX-SnippetEnd
      #++
    end
  end
end
