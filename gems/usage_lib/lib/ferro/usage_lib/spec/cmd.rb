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
    # SPDX-SnippetComment: SpecCommand, SpecExample, and SpecHeading, usage-lib 7.4.1 src/spec/cmd.rs:41-1140
    #++

    class SpecCommand
      include Model::Owned
      private_class_method :new, :allocate

      def find_subcommand(name)
        Native.command_find_subcommand(self, Arguments.string(name))
      end

      def effect_of(flags, args)
        Native.command_effect_of(self, Array(flags), Array(args))
      end
    end

    class Spec
      module Cmd
        SpecCommand = UsageLib::SpecCommand

        class SpecExample
          include Model::Owned
          private_class_method :allocate
        end

        class SpecHeading
          include Model::Owned
          private_class_method :allocate
        end
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
