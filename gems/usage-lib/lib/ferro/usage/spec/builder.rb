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
    # SPDX-SnippetComment: the builders of usage-lib 7.4.1 src/spec/builder.rs,
    #   their doc comments
    #++

    class SpecFlagBuilder
      include Model::Owned
      private_class_method :allocate

      def self.default
        new
      end
    end

    class SpecFlag
    end

    class SpecArgBuilder
      include Model::Owned
      private_class_method :allocate

      def self.default
        new
      end
    end

    class SpecArg
    end

    class SpecCommandBuilder
      include Model::Owned
      private_class_method :allocate

      def self.default
        new
      end
    end

    class SpecCommand
    end

    class Spec
      module Builder
        SpecFlagBuilder = Usage::SpecFlagBuilder
        SpecArgBuilder = Usage::SpecArgBuilder
        SpecCommandBuilder = Usage::SpecCommandBuilder
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
