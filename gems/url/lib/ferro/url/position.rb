# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

module Ferro
  module Url
    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: MIT OR Apache-2.0
    # SPDX-SnippetCopyrightText: 2013-2025 The rust-url developers
    # SPDX-SnippetComment: Position, its variants, and its docs from url
    #   2.5.9 src/slicing.rs:64-122
    #++

    class Position
      private_class_method :new

      def initialize(name, index) # :nodoc:
        @name = name
        @index = index
        freeze
      end

      def dup
        self
      end

      def clone(freeze: true)
        raise ArgumentError, "can't unfreeze #{self.class}" if freeze == false

        self
      end

      def debug
        Native.position_debug(@name)
      end

      def <=>(other)
        @index <=> other.index if other.is_a?(Position)
      end

      protected attr_reader :index # :nodoc:

      private attr_reader :name # :nodoc:

      BeforeScheme = new(:BeforeScheme, 0)
      AfterScheme = new(:AfterScheme, 1)
      BeforeUsername = new(:BeforeUsername, 2)
      AfterUsername = new(:AfterUsername, 3)
      BeforePassword = new(:BeforePassword, 4)
      AfterPassword = new(:AfterPassword, 5)
      BeforeHost = new(:BeforeHost, 6)
      AfterHost = new(:AfterHost, 7)
      BeforePort = new(:BeforePort, 8)
      AfterPort = new(:AfterPort, 9)
      BeforePath = new(:BeforePath, 10)
      AfterPath = new(:AfterPath, 11)
      BeforeQuery = new(:BeforeQuery, 12)
      AfterQuery = new(:AfterQuery, 13)
      BeforeFragment = new(:BeforeFragment, 14)
      AfterFragment = new(:AfterFragment, 15)
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
