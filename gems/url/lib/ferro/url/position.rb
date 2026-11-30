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

      def initialize(name) # :nodoc:
        @name = name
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

      def to_i
        Native.position_to_i(@name)
      end

      def <=>(other)
        to_i <=> other.to_i if other.is_a?(Position)
      end

      private attr_reader :name # :nodoc:

      BeforeScheme = new(:BeforeScheme)
      AfterScheme = new(:AfterScheme)
      BeforeUsername = new(:BeforeUsername)
      AfterUsername = new(:AfterUsername)
      BeforePassword = new(:BeforePassword)
      AfterPassword = new(:AfterPassword)
      BeforeHost = new(:BeforeHost)
      AfterHost = new(:AfterHost)
      BeforePort = new(:BeforePort)
      AfterPort = new(:AfterPort)
      BeforePath = new(:BeforePath)
      AfterPath = new(:AfterPath)
      BeforeQuery = new(:BeforeQuery)
      AfterQuery = new(:AfterQuery)
      BeforeFragment = new(:BeforeFragment)
      AfterFragment = new(:AfterFragment)
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
