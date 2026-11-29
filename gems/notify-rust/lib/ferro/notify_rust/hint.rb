# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "ferro/notify_rust/ferro_notify_rust"
require_relative "urgency"

module Ferro
  module NotifyRust
    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: MIT OR Apache-2.0
    # SPDX-SnippetCopyrightText: 2017 Hendrik Sollich
    # SPDX-SnippetComment: Hint, its variants, their documentation, and its
    #   methods from notify-rust 4.19.0 src/hints.rs:28-145
    #++

    # Extra information for the notification server: a category, a sound,
    # a position, whether the notification stays.
    #
    # The notification specification
    # (https://specifications.freedesktop.org/notification-spec/latest/hints.html)
    # standardizes many hints. Which ones a server actually implements
    # depends strongly on the server; NotifyRust.get_capabilities gives
    # some clues, but the standard mentions much more than is usually
    # available.
    #
    # Each variant is a value class that includes this module: build one
    # and pass it to Notification#hint (Linux). Invalid, the one without
    # data, is a constant. A variant's fields have no names in notify-rust,
    # so +new+ takes them by position and +to_a+ gives them back, as
    # Rust's pattern <tt>Hint::Custom(key, value)</tt> reaches them:
    # <tt>in Hint::Custom[key, value]</tt>. +new+ refuses a field of the
    # wrong type with +TypeError+, and an integer outside +i32+ with
    # +RangeError+, as Rust's type checker would refuse it. Hints compare
    # by value, as notify-rust's derive +PartialEq+ and +Hash+ do, so a
    # notification holds each one once. ImageData exists only on Linux,
    # where notify-rust's +images+ feature builds it.
    #
    # Mirrors notify-rust's +Hint+ (<tt>src/hints.rs:28-95</tt>).
    #
    # === Examples
    #
    #   Ferro::NotifyRust::Notification.new
    #     .summary("Category:email")
    #     .hint(Ferro::NotifyRust::Hint::Category.new("email"))
    #     .hint(Ferro::NotifyRust::Hint::Resident.new(true))
    #     .show
    #
    #   Ferro::NotifyRust::Hint.from_key_val("x", "12") # => Ferro::NotifyRust::Hint::X.new(12)
    #   Ferro::NotifyRust::Hint::Custom.new("x-dunst-stack-tag", "volume") => Ferro::NotifyRust::Hint::Custom[tag, _]
    #   tag # => "x-dunst-stack-tag"
    module Hint
      # Urgency, the type Hint::Urgency holds, kept before macOS deprecates
      # its constant (apple.rb), so checking a field never warns.
      URGENCY = NotifyRust::Urgency
      private_constant :URGENCY

      # If true, the server may interpret action identifiers as named icons
      # and display those.
      #
      # === Example
      #
      #   Ferro::NotifyRust::Hint::ActionIcons.new(true)
      class ActionIcons
        include TupleVariant
        include Hint

        # Creates the variant from its field, by position.
        #
        # [value] +true+ or +false+; anything else raises +TypeError+.
        def initialize(value)
          hold(Field.bool(value))
        end
      end

      # The notification's category, such as <tt>"email"</tt>; the
      # specification lists them.
      #
      # === Example
      #
      #   Ferro::NotifyRust::Hint::Category.new("email")
      class Category
        include TupleVariant
        include Hint

        # Creates the variant from its field, by position.
        #
        # [value] String, the category.
        def initialize(value)
          hold(Field.string(value))
        end
      end

      # The name of the desktop entry representing the calling application.
      # For <tt>"firefox.desktop"</tt>, use <tt>"firefox"</tt>. The server
      # may use it to find the right icon.
      #
      # === Example
      #
      #   Ferro::NotifyRust::Hint::DesktopEntry.new("firefox")
      class DesktopEntry
        include TupleVariant
        include Hint

        # Creates the variant from its field, by position.
        #
        # [value] String, the desktop entry's name.
        def initialize(value)
          hold(Field.string(value))
        end
      end

      # Display the image at this path.
      #
      # === Example
      #
      #   Ferro::NotifyRust::Hint::ImagePath.new("/usr/share/icons/hicolor/48x48/apps/firefox.png")
      class ImagePath
        include TupleVariant
        include Hint

        # Creates the variant from its field, by position.
        #
        # [value] String, the path or URI.
        def initialize(value)
          hold(Field.string(value))
        end
      end

      # Keep the notification after an action is invoked. This does not
      # work on all servers; a Timeout of Never does the job.
      #
      # === Example
      #
      #   Ferro::NotifyRust::Hint::Resident.new(true)
      class Resident
        include TupleVariant
        include Hint

        # Creates the variant from its field, by position.
        #
        # [value] +true+ or +false+; anything else raises +TypeError+.
        def initialize(value)
          hold(Field.bool(value))
        end
      end

      # Play the sound at this path.
      #
      # === Example
      #
      #   Ferro::NotifyRust::Hint::SoundFile.new("/usr/share/sounds/freedesktop/stereo/message.oga")
      class SoundFile
        include TupleVariant
        include Hint

        # Creates the variant from its field, by position.
        #
        # [value] String, the path.
        def initialize(value)
          hold(Field.string(value))
        end
      end

      # A themeable named sound from the freedesktop.org sound naming
      # specification to play when the notification pops up. Similar to an
      # icon name, but for sounds. An example would be
      # <tt>"message-new-instant"</tt>.
      #
      # === Example
      #
      #   Ferro::NotifyRust::Hint::SoundName.new("message-new-instant")
      class SoundName
        include TupleVariant
        include Hint

        # Creates the variant from its field, by position.
        #
        # [value] String, the sound's name.
        def initialize(value)
          hold(Field.string(value))
        end
      end

      # Suppress the notification sound.
      #
      # === Example
      #
      #   Ferro::NotifyRust::Hint::SuppressSound.new(true)
      class SuppressSound
        include TupleVariant
        include Hint

        # Creates the variant from its field, by position.
        #
        # [value] +true+ or +false+; anything else raises +TypeError+.
        def initialize(value)
          hold(Field.bool(value))
        end
      end

      # When set, the server treats the notification as transient and
      # bypasses its persistence capability, if it has one.
      #
      # === Example
      #
      #   Ferro::NotifyRust::Hint::Transient.new(true)
      class Transient
        include TupleVariant
        include Hint

        # Creates the variant from its field, by position.
        #
        # [value] +true+ or +false+; anything else raises +TypeError+.
        def initialize(value)
          hold(Field.bool(value))
        end
      end

      # Lets the notification point to a certain x position on the screen.
      # Requires Y.
      #
      # === Example
      #
      #   Ferro::NotifyRust::Hint::X.new(100)
      class X
        include TupleVariant
        include Hint

        # Creates the variant from its field, by position.
        #
        # [value] Integer within a 32-bit signed range, the position.
        def initialize(value)
          hold(Field.i32(value))
        end
      end

      # Lets the notification point to a certain y position on the screen.
      # Requires X.
      #
      # === Example
      #
      #   Ferro::NotifyRust::Hint::Y.new(100)
      class Y
        include TupleVariant
        include Hint

        # Creates the variant from its field, by position.
        #
        # [value] Integer within a 32-bit signed range, the position.
        def initialize(value)
          hold(Field.i32(value))
        end
      end

      # The notification's Urgency: Low, Normal, or Critical.
      #
      # === Example
      #
      #   Ferro::NotifyRust::Hint::Urgency.new(Ferro::NotifyRust::Urgency::Critical)
      class Urgency
        include TupleVariant
        include Hint

        # Creates the variant from its field, by position.
        #
        # [value] Ferro::NotifyRust::Urgency.
        def initialize(value)
          hold(Field.of(URGENCY, value))
        end
      end

      # A hint of your own with a text value, when you need to pass
      # something entirely different. A notification keeps one per +key+:
      # the last one set.
      #
      # === Example
      #
      #   Ferro::NotifyRust::Hint::Custom.new("x-canonical-private-synchronous", "volume")
      class Custom
        include TupleVariant
        include Hint

        # Creates the variant from its fields, by position.
        #
        # [key] String, the hint's name.
        # [value] String, its value.
        def initialize(key, value)
          hold(Field.string(key), Field.string(value))
        end
      end

      # A hint of your own with an integer value. A notification keeps one
      # per +key+: the last one set.
      #
      # === Example
      #
      #   Ferro::NotifyRust::Hint::CustomInt.new("value", 42)
      class CustomInt
        include TupleVariant
        include Hint

        # Creates the variant from its fields, by position.
        #
        # [key] String, the hint's name.
        # [value] Integer within a 32-bit signed range, its value.
        def initialize(key, value)
          hold(Field.string(key), Field.i32(value))
        end
      end

      # The hint without data.
      class Unit # :nodoc:
        include UnitVariant
        include Hint

        # [name] Symbol, the notify-rust variant's name.
        def initialize(name)
          @name = name
          freeze
        end

        private def to_native
          [@name]
        end
      end
      private_constant :Unit

      # Only used by notify-rust's own notification server, which it does
      # not compile.
      Invalid = Unit.new(:Invalid)

      # The hint for a name and value as text, the way a command line
      # passes them: <tt>action-icons</tt>, <tt>resident</tt>,
      # <tt>suppress-sound</tt>, and <tt>transient</tt> take
      # <tt>"true"</tt> or <tt>"false"</tt>; +x+ and +y+ take a number;
      # +category+, <tt>desktop-entry</tt>, <tt>image-path</tt>,
      # <tt>sound-file</tt>, and <tt>sound-name</tt> take any text. Raises
      # +ArgumentError+ with notify-rust's reason otherwise, such as
      # <tt>unknown name</tt>. Mirrors <tt>Hint::from_key_val</tt>
      # (<tt>src/hints.rs:128-144</tt>).
      #
      # [name] String, the hint's specification name.
      # [value] String, its value.
      #
      # === Example
      #
      #   Ferro::NotifyRust::Hint.from_key_val("resident", "true") # => Ferro::NotifyRust::Hint::Resident.new(true)
      def self.from_key_val(name, value)
        from_native(Native.hint_from_key_val(NotifyRust.__send__(:string, name), NotifyRust.__send__(:string, value)))
      end

      # The hint the native layer's +tag+ names.
      def self.from_native(tag) # :nodoc:
        name, *values = tag
        return Invalid if name == :Invalid
        if name == :Urgency
          return Hint::Urgency.new((_ = URGENCY).__send__(:from_native, values.first))
        end

        const_get(String(name), false).new(*values.map(&:freeze))
      end
      private_class_method :from_native

      # The hint's value if it is +true+ or +false+: for ActionIcons,
      # Resident, SuppressSound, and Transient; +nil+ for the rest. Mirrors
      # <tt>Hint::as_bool</tt> (<tt>src/hints.rs:97-107</tt>).
      #
      # === Example
      #
      #   Ferro::NotifyRust::Hint::Resident.new(true).as_bool # => true
      def as_bool
        Native.hint_as_bool(to_native)
      end

      # The hint's value if it is an integer: for X and Y; +nil+ for the
      # rest, CustomInt included. Mirrors <tt>Hint::as_i32</tt>
      # (<tt>src/hints.rs:109-115</tt>).
      #
      # === Example
      #
      #   Ferro::NotifyRust::Hint::X.new(3).as_i32 # => 3
      def as_i32
        Native.hint_as_i32(to_native)
      end

      # The hint's value if it is text: for DesktopEntry, ImagePath,
      # SoundFile, and SoundName; +nil+ for the rest, Category and Custom
      # included. Mirrors <tt>Hint::as_str</tt> (<tt>src/hints.rs:117-126</tt>).
      #
      # === Example
      #
      #   Ferro::NotifyRust::Hint::SoundName.new("bell").as_str # => "bell"
      def as_str
        Native.hint_as_str(to_native)
      end

      # notify-rust's derived +Debug+ text for this hint
      # (<tt>src/hints.rs:39</tt>), formatted by Rust. +inspect+ stays
      # Ruby's.
      #
      # === Example
      #
      #   Ferro::NotifyRust::Hint::Custom.new("x-dunst-stack-tag", "volume").debug
      #   # => "Custom(\"x-dunst-stack-tag\", \"volume\")"
      def debug
        Native.hint_debug(to_native)
      end

      # The tag the native layer takes: the variant's name, then its
      # fields, with an Urgency as its name.
      private def to_native
        name = self.class.name.split("::").last.to_sym
        values = (_ = self).deconstruct.map { |value| value.is_a?(URGENCY) ? (_ = value).__send__(:to_native) : value }
        [name, *values]
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
