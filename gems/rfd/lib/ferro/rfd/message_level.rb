# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require "ferro/rfd/ferro_rfd"

module Ferro
  module Rfd
    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: MIT
    # SPDX-SnippetCopyrightText: 2022 Bartłomiej Maryńczak
    # SPDX-SnippetComment: MessageLevel and set_level's docs from rfd 0.18.0
    #   src/message_dialog.rs:33-40, 153-159
    #++

    class MessageLevel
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
        Native.message_level_debug(@name)
      end

      def to_i
        Native.message_level_to_i(@name)
      end

      Info = new(:Info)

      Warning = new(:Warning)

      Error = new(:Error)

      def self.default
        Info
      end

      def self.variant(level) # :nodoc:
        case level
        when MessageLevel then level.instance_variable_get(:@name)
        else raise TypeError, "wrong argument type #{level.class} (expected #{self})"
        end
      end
      private_class_method :variant

      def self.from_native(name) # :nodoc:
        const_get(name, false)
      end
      private_class_method :from_native
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
