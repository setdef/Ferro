# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "ferro/notify_rust/ferro_notify_rust"

module Ferro
  module NotifyRust
    # What notify-rust's tuple variants share here, such as
    # <tt>Timeout::Milliseconds(u32)</tt> or <tt>Hint::Custom(String,
    # String)</tt>. Rust reaches their fields by position, with a pattern:
    # <tt>Timeout::Milliseconds(ms) => ...</tt>.
    #
    # So +new+ takes the fields by position, #deconstruct and #to_a give
    # them back, and no reader names them, since notify-rust names none
    # (doc/contributors/design/translation.md): <tt>ms, = timeout.to_a</tt>
    # and the pattern <tt>in Timeout::Milliseconds[ms]</tt> both read as
    # Rust's does. Ruby's +Data+ would name them in readers, keywords,
    # +to_h+, and +with+, so each variant is a plain class, as
    # ferro-rfd's and ferro-time's are. It is frozen, and so are its
    # +dup+, its +clone+, and a +Marshal+ copy, as a +Data+ value's are,
    # so a Ractor can share it. It compares by class and fields, as
    # notify-rust's derived +PartialEq+ does. Private to the gem.
    #
    # === Example
    #
    #   Ferro::NotifyRust::Timeout::Milliseconds.new(6000).to_a # => [6000]
    module TupleVariant # :nodoc:
      # The variant's fields, in order, for Ruby's array patterns:
      # <tt>in Hint::Custom[key, value]</tt>.
      def deconstruct
        @fields
      end

      # The variant's fields, in order, as #deconstruct gives them.
      #
      # === Example
      #
      #   Ferro::NotifyRust::Hint::Custom.new("k", "v").to_a # => ["k", "v"]
      def to_a
        deconstruct
      end

      # Whether +other+ is the same variant with equal fields.
      #
      # [other] Object.
      def ==(other)
        other.instance_of?(self.class) && (_ = other).deconstruct == deconstruct
      end

      # Whether +other+ is the same variant with +eql?+ fields, so variants
      # work as Hash keys and in a Set.
      #
      # [other] Object.
      def eql?(other)
        other.instance_of?(self.class) && (_ = other).deconstruct.eql?(deconstruct)
      end

      # A hash of the variant and its fields, agreeing with #eql?.
      def hash
        [self.class, *@fields].hash
      end

      # The fields, for +Marshal+.
      def marshal_dump
        @fields
      end

      # Builds the copy +Marshal+ loads from +fields+, as +new+ would,
      # refusing a field +new+ would refuse.
      #
      # [fields] Array, the variant's fields.
      def marshal_load(fields)
        __send__(:initialize, *fields)
      end

      # Keeps +fields+, each already as Rust holds it, and freezes the
      # variant.
      private def hold(*fields)
        @fields = fields.freeze
        freeze
      end

      # Keeps a copy frozen, as +dup+ and +clone+ keep a +Data+ value.
      private def initialize_copy(original)
        super
        freeze
      end
    end

    # The field types notify-rust's variants hold, each as the variant
    # takes it where it is built. Each returns the value Rust holds, or
    # raises what Rust's type checker would refuse, in Ruby's words. Private
    # to the gem.
    module Field # :nodoc:
      # A +String+ field: +value+ as NotifyRust's +string+ takes it, frozen.
      def self.string(value)
        NotifyRust.__send__(:string, value)
      end

      # A +bool+ field: +true+ or +false+; anything else raises
      # +TypeError+, as only a +bool+ is one in Rust.
      def self.bool(value)
        return value if true.equal?(value) || false.equal?(value)

        raise TypeError, "no implicit conversion of #{value.nil? ? 'nil' : value.class} into true or false"
      end

      # An +i32+ field: the Integer magnus converts +value+ to, which
      # raises +TypeError+ or +RangeError+ as it does.
      def self.i32(value)
        Native.i32(value)
      end

      # A +u32+ field, as #i32 is for an +i32+.
      def self.u32(value)
        Native.u32(value)
      end

      # A field of the gem's type +type+, such as Urgency: +value+ if it is
      # one; anything else raises +TypeError+.
      def self.of(type, value)
        object = _ = value
        return object if object.is_a?(type)

        raise TypeError, "no implicit conversion of #{object.nil? ? 'nil' : object.class} into #{type}"
      end
    end

    private_constant :TupleVariant, :Field
  end
end
