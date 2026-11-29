# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: Apache-2.0 OR MIT
#++

module Ferro
  module GlobalHotkey
    # The methods of an error class whose Rust variant is a tuple with one
    # field, such as <tt>Error::FailedToRegister(String)</tt>.
    #
    # Rust builds such a value from its field alone,
    # <tt>Error::FailedToRegister("F24".into())</tt>, and its message is
    # the +Display+ text the crate derives from that field. So +new+ takes
    # the field, and the message is the crate's text for it, which Rust
    # formats from the rebuilt value, as #debug formats the +Debug+ text.
    # A field of the wrong type raises +TypeError+ there, as Rust's type
    # checker would refuse it.
    #
    # Rust reaches the field by position, with a pattern:
    # <tt>Err(Error::FailedToRegister(reason)) => ...</tt>. The field has
    # no name, so the class gives it none either: #deconstruct and #to_a
    # return it in a one-element Array, and Ruby's pattern
    # <tt>in Error::FailedToRegister[reason]</tt> reads as Rust's does
    # (doc/contributors/design/translation.md).
    #
    # Each class that includes this says what its field holds: a String,
    # a Hotkey::HotKey, a Hotkey::HotKeyParseError, or an +io::Error+ as a
    # +SystemCallError+ or +IOError+.
    #
    # === Example
    #
    #   begin
    #     manager.register(hotkey)
    #   rescue Ferro::GlobalHotkey::Error => e
    #     case e
    #     in Ferro::GlobalHotkey::Error::AlreadyRegistered[taken] then warn "#{taken} is taken"
    #     in Ferro::GlobalHotkey::Error::FailedToRegister[reason] then warn reason
    #     else raise
    #     end
    #   end
    module TupleVariant # :nodoc:
      # Creates the error holding +field+, with the crate's message for it.
      #
      # [field] The variant's field, of the type its class names.
      #
      # === Example
      #
      #   Ferro::GlobalHotkey::Error::FailedToRegister.new("F24").message # => "Unable to register hotkey: F24"
      def initialize(field)
        @field = check(field)
        super(Native.error_display(GlobalHotkey.__send__(:variant_path, self), native_field))
      end

      # The variant's field, in an Array of one, for Ruby's array patterns.
      #
      # === Example
      #
      #   error in Ferro::GlobalHotkey::Error::FailedToRegister[reason]
      def deconstruct
        [@field]
      end

      # The variant's field, in an Array of one, as #deconstruct.
      #
      # === Example
      #
      #   reason, = error.to_a
      def to_a
        deconstruct
      end

      # The crate's +Debug+ text for this variant, which Rust formats from
      # a value it rebuilds from the field; +inspect+ stays Ruby's.
      #
      # === Example
      #
      #   Ferro::GlobalHotkey::Error::FailedToRegister.new("F24").debug # => "FailedToRegister(\"F24\")"
      def debug
        Native.error_debug(GlobalHotkey.__send__(:variant_path, self), native_field)
      end

      # The field to keep, a String here, as most variants hold; a class
      # whose field is another type checks for that instead. What converts
      # to a String implicitly is that String, frozen.
      private def check(field)
        text = String.try_convert(field)
        raise TypeError, "no implicit conversion of #{field.class} into String" unless text

        -text
      end

      # The field as the native layer rebuilds it.
      private def native_field
        @field
      end
    end

    private_constant :TupleVariant

    # The path under this module of the gem's class that +error+ is an
    # instance of, which names the Rust type the native layer rebuilds:
    # <tt>"Error::FailedToRegister"</tt>, or for an instance of a subclass
    # of it, the same.
    def self.variant_path(error) # :nodoc:
      prefix = "#{GlobalHotkey}::"
      ancestor = error.class.ancestors.find { |klass| klass.is_a?(Class) && klass.name&.start_with?(prefix) }
      raise TypeError, "#{error.class} is no error type of #{GlobalHotkey}" unless ancestor

      (ancestor.name || "").delete_prefix(prefix)
    end
    private_class_method :variant_path
  end
end
