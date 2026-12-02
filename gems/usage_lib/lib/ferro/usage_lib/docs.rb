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
    # SPDX-SnippetComment: usage-lib 7.5.0's docs::cli, src/docs/cli/mod.rs:1-40
    #   and src/docs/cli/style.rs:1-47
    #++

    module Docs
      module Cli
        class Style
          include Model::Frozen

          private_class_method :new

          def initialize(coloured) # :nodoc:
            @coloured = coloured
            freeze
          end

          PLAIN = new(false)

          COLOURED = new(true)

          def self.auto
            Native.style_auto ? COLOURED : PLAIN
          end

          def ==(other)
            other.is_a?(Style) && other.__send__(:coloured) == @coloured
          end

          def debug
            Native.style_debug(@coloured)
          end

          private def coloured
            @coloured
          end
        end

        def self.render_help(spec, cmd, long)
          Native.render_help(spec, cmd, Arguments.boolean(long))
        end

        def self.render_help_styled(spec, cmd, long, style)
          Native.render_help_styled(spec, cmd, Arguments.boolean(long), Cli.__send__(:coloured, style))
        end

        def self.render_runtime_help(spec, cmd, long, style, env)
          Arguments.settle(
            Native.render_runtime_help(spec, cmd, Arguments.boolean(long), Cli.__send__(:coloured, style), env && Arguments.env(env)),
          )
        end

        private_class_method def self.coloured(style)
          raise TypeError, "wrong argument type #{style.class} (expected Ferro::UsageLib::Docs::Cli::Style)" unless style.is_a?(Style)

          style.__send__(:coloured)
        end
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
