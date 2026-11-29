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
    # SPDX-SnippetComment: usage-lib 7.4.1's docs::cli, src/docs/cli/mod.rs:1-40
    #   and src/docs/cli/style.rs:1-47
    #++

    # Documentation from a spec: Rust's module <tt>usage::docs</tt>.
    # Docs::Cli writes a help page, Docs::Markdown a reference in Markdown,
    # and Docs::Manpage a man page.
    module Docs
      # A program's help page, as its <tt>--help</tt> prints it: Rust's
      # module <tt>usage::docs::cli</tt>.
      #
      # === Example
      #
      #   spec = Ferro::Usage::Spec.parse_file("proof.usage.kdl")
      #   puts Ferro::Usage::Docs::Cli.render_help(spec, spec.cmd, false)
      module Cli
        # Whether a help page is drawn with ANSI colour: PLAIN or COLOURED.
        # A frozen value, as Rust's +Copy+ type is; styles compare by
        # value, as its derived +PartialEq+ does. Mirrors usage's +Style+
        # (<tt>src/docs/cli/style.rs:3-47</tt>).
        class Style
          include Model::Frozen

          private_class_method :new

          # Keeps whether the style colours.
          def initialize(coloured)
            @coloured = coloured
            freeze
          end

          # Plain text, for a pipe or a generated file; ANSI escapes the
          # help itself holds are removed too. Mirrors <tt>Style::PLAIN</tt>.
          PLAIN = new(false)

          # ANSI colour, wherever the page goes. Mirrors <tt>Style::COLOURED</tt>.
          COLOURED = new(true)

          # COLOURED when the process's standard output (file descriptor
          # 1, whatever <tt>$stdout</tt> is) is a terminal or
          # +CLICOLOR_FORCE+ is set, and +NO_COLOR+ is not; else PLAIN.
          # Mirrors <tt>Style::auto</tt> (<tt>src/docs/cli/style.rs:17-34</tt>).
          def self.auto
            Native.style_auto ? COLOURED : PLAIN
          end

          # Whether +other+ is the same style.
          def ==(other)
            other.is_a?(Style) && other.__send__(:coloured) == @coloured
          end

          # usage's derived +Debug+ text, formatted by Rust.
          def debug
            Native.style_debug(@coloured)
          end

          # Whether the style colours, for the native layer.
          private def coloured
            @coloured
          end
        end

        # The help page of +cmd+, a command of +spec+, in plain text: the
        # short page, or the long one, as <tt>--help</tt> prints it, when
        # +long+. Runs nothing: a <tt>choices run=</tt> is described, not
        # listed. Mirrors <tt>docs::cli::render_help</tt>
        # (<tt>src/docs/cli/mod.rs:9-11</tt>).
        #
        # [spec] Spec.
        # [cmd] SpecCommand.
        # [long] +true+ or +false+.
        def self.render_help(spec, cmd, long)
          Native.render_help(spec, cmd, long == true)
        end

        # As Cli.render_help, in +style+. Mirrors
        # <tt>docs::cli::render_help_styled</tt> (<tt>src/docs/cli/mod.rs:13-20</tt>).
        #
        # [spec] Spec.
        # [cmd] SpecCommand.
        # [long] +true+ or +false+.
        # [style] Style.
        def self.render_help_styled(spec, cmd, long, style)
          Native.render_help_styled(spec, cmd, long == true, Cli.__send__(:coloured, style))
        end

        # The help page of a program that is running: as
        # Cli.render_help_styled, but each <tt>choices run=</tt> on the page
        # is run, with +env+ added to its environment, and what it prints
        # listed. Releases the GVL while the commands run. Mirrors
        # <tt>docs::cli::render_runtime_help</tt> (<tt>src/docs/cli/mod.rs:22-40</tt>).
        #
        # [spec] Spec.
        # [cmd] SpecCommand.
        # [long] +true+ or +false+.
        # [style] Style.
        # [env] Hash of String to String, or +nil+.
        def self.render_runtime_help(spec, cmd, long, style, env)
          Arguments.settle(
            Native.render_runtime_help(spec, cmd, long == true, Cli.__send__(:coloured, style), env && Arguments.env(env)),
          )
        end

        # Whether +style+, a Style, colours.
        private_class_method def self.coloured(style)
          raise TypeError, "wrong argument type #{style.class} (expected Ferro::Usage::Docs::Cli::Style)" unless style.is_a?(Style)

          style.__send__(:coloured)
        end
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
