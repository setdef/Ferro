# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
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

    # How serious a message is.
    #
    # A message box that says "Saved" and one that says "Your disk is
    # full" should not look alike. Each system marks the difference with
    # an icon, and some with a sound.
    #
    # These three values name the levels rfd offers. Pass one to
    # MessageDialog#set_level; depending on the system, the dialog shows an
    # icon for information, a warning, or an error. Without one, a dialog
    # is Info.
    #
    # Mirrors rfd's +MessageLevel+ (<tt>src/message_dialog.rs:153-159</tt>).
    #
    # === Examples
    #
    #   Ferro::Rfd::MessageDialog.new
    #     .set_level(Ferro::Rfd::MessageLevel::Warning)
    #     .set_description("The file changed on disk.")
    #     .show
    #
    #   Ferro::Rfd::MessageLevel.default # => Ferro::Rfd::MessageLevel::Info
    class MessageLevel
      private_class_method :new

      # Creates the level named +name+. The three constants are the only
      # instances.
      #
      # [name] Symbol, the rfd variant's name.
      def initialize(name)
        @name = name
        freeze
      end

      # The value itself. rfd derives +Copy+ and +Clone+ for MessageLevel
      # (<tt>src/message_dialog.rs:153</tt>), so a Rust copy equals its
      # original. This value is frozen, so a copy would be the same value, as
      # Ruby answers for an Integer.
      def dup
        self
      end

      # The value itself, as #dup is. Asking for an unfrozen clone raises
      # +ArgumentError+, as it does for an Integer, since every MessageLevel
      # is frozen.
      #
      # [freeze] +true+, +false+, or +nil+, as Object#clone takes it.
      def clone(freeze: true)
        raise ArgumentError, "can't unfreeze #{self.class}" if freeze == false

        self
      end

      # rfd's derived +Debug+ text for this level, formatted by Rust: the
      # variant's name. +inspect+ stays Ruby's.
      #
      # Mirrors rfd's derived +Debug+ (<tt>src/message_dialog.rs:153</tt>).
      #
      # === Example
      #
      #   Ferro::Rfd::MessageLevel::Error.debug # => "Error"
      def debug
        Native.message_level_debug(@name)
      end

      # Information: the default.
      Info = new(:Info)

      # A warning.
      Warning = new(:Warning)

      # An error.
      Error = new(:Error)

      # The level a dialog has until you set one: Info. Mirrors rfd's
      # derived +Default+.
      #
      # === Example
      #
      #   Ferro::Rfd::MessageLevel.default # => Ferro::Rfd::MessageLevel::Info
      def self.default
        Info
      end

      # The variant name the native layer takes for +level+, if it is a
      # MessageLevel; otherwise raises +TypeError+ as Ruby does for a wrong
      # argument type. rfd's enum has no such method, so it stays private.
      def self.variant(level) # :nodoc:
        case level
        when MessageLevel then level.instance_variable_get(:@name)
        else raise TypeError, "wrong argument type #{level.class} (expected #{self})"
        end
      end
      private_class_method :variant
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
