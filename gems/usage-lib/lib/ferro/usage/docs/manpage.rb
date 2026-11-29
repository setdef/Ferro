# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT
#++

module Ferro
  module Usage
    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: MIT
    # SPDX-SnippetCopyrightText: 2025 Jeff Dickey
    # SPDX-SnippetComment: usage-lib 7.4.1's docs::manpage, src/docs/manpage/renderer.rs:1-36
    #++

    module Docs
      # A spec's Unix man page, in roff: Rust's module
      # <tt>usage::docs::manpage</tt>, which the usage CLI's
      # <tt>usage generate manpage</tt> runs.
      #
      # === Example
      #
      #   spec = Ferro::Usage::Spec.parse_file("mycli.usage.kdl")
      #   File.write("mycli.1", Ferro::Usage::Docs::Manpage::ManpageRenderer.new(spec).render)
      module Manpage
        # Renders a spec's man page: its name, synopsis, description,
        # options, arguments, commands, configuration, exit status, and
        # examples.
        #
        # Build one with ManpageRenderer.new, choose the manual section with
        # #with_section, and #render it, as often as you like. #with_section
        # changes the renderer and answers it, as Rust's takes the renderer
        # and answers the changed one; a frozen renderer refuses it with
        # +FrozenError+. The renderer holds a copy of the spec, as Rust's
        # takes it by value, and +dup+ and +clone+ copy the renderer, as
        # usage's +Clone+ does.
        #
        # Mirrors usage's +ManpageRenderer+ (<tt>src/docs/manpage/renderer.rs:6-36</tt>).
        class ManpageRenderer
          # A renderer of +spec+'s page, in manual section 1. Mirrors
          # <tt>ManpageRenderer::new</tt> (<tt>src/docs/manpage/renderer.rs:14-20</tt>).
          #
          # [spec] Spec.
          def self.new(spec)
            Native.manpage_new(spec)
          end

          # A renderer of its own with the same spec and section, as
          # usage's +Clone+.
          def dup
            Native.manpage_copy(self)
          end

          # As #dup, and frozen if this renderer is, or as +freeze+ says.
          def clone(freeze: nil)
            copy = dup
            copy.freeze if freeze || (freeze.nil? && frozen?)
            copy
          end

          # usage's derived +Debug+ text, formatted by Rust. +inspect+
          # stays Ruby's.
          def debug
            Native.manpage_debug(self)
          end

          # Renders for manual section +section+, 1 by default: 1 for user
          # commands, 5 for file formats, 7 for miscellany, 8 for system
          # administration. Mirrors <tt>ManpageRenderer::with_section</tt>
          # (<tt>src/docs/manpage/renderer.rs:22-32</tt>).
          #
          # [section] Integer from 0 to 255, as Rust's +u8+.
          def with_section(section)
            raise FrozenError.new("can't modify frozen #{self.class}: #{inspect}", receiver: self) if frozen?

            Native.manpage_with_section(self, section)
            self
          end

          # The man page, in roff. Mirrors <tt>ManpageRenderer::render</tt>
          # (<tt>src/docs/manpage/renderer.rs:34-36</tt>).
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
