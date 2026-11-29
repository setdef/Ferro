# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

module Ferro
  module NotifyRust
    # What notify-rust's variants without data share here, such as
    # <tt>Timeout::Never</tt> or <tt>CloseReason::Expired</tt>. Each is a
    # constant of its enum, as <tt>Timeout::Never</tt> names one value in
    # Rust, where every copy of it is that value: the type derives
    # +PartialEq+. A Ruby copy of the constant, made by +dup+, +clone+, or
    # +Marshal+, is therefore equal to it, hashes as it does, and is
    # frozen, as a +Data+ value's copy is. A +Copy+ type also includes
    # CopyValue, whose +dup+ and +clone+ answer the constant itself, so
    # only +Marshal+ makes a copy of it. Private to the gem.
    module UnitVariant # :nodoc:
      # Whether +other+ is the same variant of the same enum.
      #
      # [other] Object.
      def ==(other)
        other.instance_of?(self.class) && (_ = other).__send__(:to_native) == __send__(:to_native)
      end

      # Whether +other+ is the same variant of the same enum, so variants
      # work as Hash keys and in a Set.
      #
      # [other] Object.
      def eql?(other)
        self == other
      end

      # A hash of the enum and the variant, agreeing with #eql?.
      def hash
        [self.class, __send__(:to_native)].hash
      end

      # The variant's name, for +Marshal+.
      def marshal_dump
        instance_variable_get(:@name)
      end

      # Builds the copy +Marshal+ loads from +name+, frozen.
      #
      # [name] Symbol, the variant's name.
      def marshal_load(name)
        instance_variable_set(:@name, name)
        freeze
      end

      # Keeps a copy frozen, as +dup+ and +clone+ keep a +Data+ value.
      private def initialize_copy(original)
        super
        freeze
      end
    end

    private_constant :UnitVariant
  end
end
