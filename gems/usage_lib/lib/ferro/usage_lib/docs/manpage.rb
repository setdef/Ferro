# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT
#++

module Ferro
  module UsageLib
    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: MIT
    # SPDX-SnippetCopyrightText: 2025 Jeff Dickey
    # SPDX-SnippetComment: usage-lib 7.5.0's docs::manpage, src/docs/manpage/renderer.rs:1-36
    #++

    module Docs
      module Manpage
        class ManpageRenderer
          include Model::Owned
          private_class_method :allocate

          def self.new(spec)
            _ = Native.manpage_new(self, spec)
          end

          def debug
            Native.manpage_debug(self)
          end

          def with_section(section)
            raise FrozenError.new("can't modify frozen #{self.class}: #{inspect}", receiver: self) if frozen?

            Native.manpage_with_section(self, section)
            self
          end

          def render
            Arguments.settle(Native.manpage_render(self))
          end
        end
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
