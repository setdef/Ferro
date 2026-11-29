# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT
#++

require "ferro/rfd/ferro_rfd"
require_relative "tuple_variant"

module Ferro
  module Rfd
    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: MIT
    # SPDX-SnippetCopyrightText: 2022 Bartłomiej Maryńczak
    # SPDX-SnippetComment: MessageButtons and set_buttons' docs from rfd 0.18.0
    #   src/message_dialog.rs:56-65, 161-177
    #++

    # The buttons a message dialog offers.
    #
    # A message either informs ("OK") or asks ("Yes", "No", "Cancel"), and
    # the buttons tell the user which. Labels in the user's language come
    # from the system, and an app sometimes wants its own words instead:
    # "Save", "Don't Save".
    #
    # The four constants are the standard sets. The three classes below
    # carry labels of your own. Every one of them is a MessageButtons, as
    # every variant of a Rust enum has the enum's type. Pass any to
    # MessageDialog#set_buttons:
    #
    # - Ok: a single OK button. The default.
    # - OkCancel: OK and Cancel.
    # - YesNo: Yes and No.
    # - YesNoCancel: Yes, No, and Cancel.
    # - OkCustom: one button labelled as you say.
    # - OkCancelCustom: two buttons labelled as you say.
    # - YesNoCancelCustom: three buttons labelled as you say.
    #
    # On Windows, custom labels need rfd's <tt>common-controls-v6</tt>
    # feature, which you choose at install
    # (<tt>gem install ferro-rfd -- --features=common-controls-v6</tt>, or
    # Bundler's +build.ferro-rfd+ setting). With it, rfd shows a task
    # dialog, and MessageDialog#show returns MessageDialogResult::Custom
    # with the label pressed. rfd asks a Rust application to select version
    # 6 of Windows' common controls in its manifest; +ruby.exe+'s does not,
    # so ferro-rfd's extension carries that manifest, which Windows applies
    # to the extension alone. Without the feature, rfd shows +MessageBoxW+:
    # the custom sets show OK, OK and Cancel, or Yes, No, and Cancel, and
    # MessageDialog#show returns MessageDialogResult::Ok, Cancel, Yes, or No
    # for them.
    #
    # Mirrors rfd's +MessageButtons+ (<tt>src/message_dialog.rs:161-177</tt>).
    #
    # === Examples
    #
    #   Ferro::Rfd::MessageDialog.new
    #     .set_description("Delete the file?")
    #     .set_buttons(Ferro::Rfd::MessageButtons::YesNo)
    #     .show
    #
    #   labels = Ferro::Rfd::MessageButtons::OkCancelCustom.new("Save", "Don't Save")
    #   Ferro::Rfd::MessageDialog.new.set_buttons(labels).show
    #   # => Ferro::Rfd::MessageDialogResult::Custom.new("Save") when the user saves
    module MessageButtons
      # A standard set: the class of the four constants. Private to the
      # gem; the four constants are its only instances.
      class Value # :nodoc:
        include MessageButtons

        private_class_method :new

        # Creates the set named +name+.
        #
        # [name] Symbol, the rfd variant's name.
        def initialize(name)
          @name = name
          freeze
        end

        # The variant's name, which the native layer takes.
        private attr_reader :name
      end
      private_constant :Value

      # A single OK button: the default.
      Ok = Value.__send__(:new, :Ok)

      # OK and Cancel.
      OkCancel = Value.__send__(:new, :OkCancel)

      # Yes and No.
      YesNo = Value.__send__(:new, :YesNo)

      # Yes, No, and Cancel.
      YesNoCancel = Value.__send__(:new, :YesNoCancel)

      # One button with your label. rfd's <tt>OkCustom(String)</tt>: the
      # label is the variant's one field, which #deconstruct and #to_a give
      # back, as Rust's pattern <tt>OkCustom(ok)</tt> reaches it.
      #
      # === Example
      #
      #   buttons = Ferro::Rfd::MessageButtons::OkCustom.new("Got it")
      #   buttons => Ferro::Rfd::MessageButtons::OkCustom[label]
      #   label # => "Got it"
      class OkCustom
        include TupleVariant
        include MessageButtons

        # Creates the set, labelled +ok+.
        #
        # [ok] String, the button's label; anything else raises
        #      +TypeError+, as Rust's type checker would refuse it.
        def initialize(ok)
          hold(ok)
        end
      end

      # Two buttons with your labels, OK's first and Cancel's second.
      # rfd's <tt>OkCancelCustom(String, String)</tt>, reached by position.
      #
      # === Example
      #
      #   buttons = Ferro::Rfd::MessageButtons::OkCancelCustom.new("Save", "Don't Save")
      #   buttons.to_a # => ["Save", "Don't Save"]
      class OkCancelCustom
        include TupleVariant
        include MessageButtons

        # Creates the set, labelled +ok+ and +cancel+.
        #
        # [ok] String, the first button's label.
        # [cancel] String, the second button's label.
        def initialize(ok, cancel)
          hold(ok, cancel)
        end
      end

      # Three buttons with your labels: Yes's, No's, and Cancel's. rfd's
      # <tt>YesNoCancelCustom(String, String, String)</tt>, reached by
      # position.
      #
      # === Example
      #
      #   buttons = Ferro::Rfd::MessageButtons::YesNoCancelCustom.new("Save", "Discard", "Keep Editing")
      #   buttons => Ferro::Rfd::MessageButtons::YesNoCancelCustom[_, no, _]
      #   no # => "Discard"
      class YesNoCancelCustom
        include TupleVariant
        include MessageButtons

        # Creates the set, labelled +yes+, +no+, and +cancel+.
        #
        # [yes] String, the first button's label.
        # [no] String, the second button's label.
        # [cancel] String, the third button's label.
        def initialize(yes, no, cancel)
          hold(yes, no, cancel)
        end
      end

      # rfd's derived +Debug+ text for this set, formatted by Rust: the
      # variant's name, and a custom set's labels as Rust quotes them, such
      # as <tt>OkCustom("Got it")</tt>. +inspect+ stays Ruby's.
      #
      # Mirrors rfd's derived +Debug+ (<tt>src/message_dialog.rs:161</tt>).
      #
      # === Example
      #
      #   Ferro::Rfd::MessageButtons::YesNo.debug # => "YesNo"
      #   Ferro::Rfd::MessageButtons::OkCustom.new("Got it").debug # => "OkCustom(\"Got it\")"
      def debug
        Native.message_buttons_debug(MessageButtons.__send__(:variant, self))
      end

      # The set a dialog has until you choose one: Ok. Mirrors rfd's derived
      # +Default+.
      #
      # === Example
      #
      #   Ferro::Rfd::MessageButtons.default # => Ferro::Rfd::MessageButtons::Ok
      def self.default
        Ok
      end

      # The tagged Array the native layer takes for +buttons+:
      # <tt>[:Ok]</tt>, or the variant and its labels. The variant is the
      # class matched, so a subclass is the variant it inherits. Anything
      # else, a stranger that includes this module among them, raises
      # +TypeError+, as Rust's type checker would refuse it.
      def self.variant(buttons) # :nodoc:
        case buttons
        when Value then [buttons.__send__(:name)]
        when OkCustom then [:OkCustom, *labels(buttons)]
        when OkCancelCustom then [:OkCancelCustom, *labels(buttons)]
        when YesNoCancelCustom then [:YesNoCancelCustom, *labels(buttons)]
        else raise TypeError, "wrong argument type #{buttons.class} (expected #{self})"
        end
      end
      private_class_method :variant

      # A custom set's labels, each refused unless it is a String.
      def self.labels(buttons) # :nodoc:
        buttons.deconstruct.map { |text| Rfd.__send__(:string, text) }
      end
      private_class_method :labels
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
