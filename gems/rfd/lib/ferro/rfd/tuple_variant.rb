# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT
#++

module Ferro
  module Rfd
    # What rfd's tuple variants share here: MessageButtons::OkCustom,
    # OkCancelCustom, and YesNoCancelCustom, and
    # MessageDialogResult::Custom. Each holds Strings that Rust reaches by
    # position, as in <tt>MessageDialogResult::Custom(label) => ...</tt>.
    #
    # So +new+ takes the fields by position, #deconstruct and #to_a give
    # them back, and no reader names them, since rfd names none
    # (doc/contributors/design/translation.md). Ruby's +Data+ would name
    # them in readers, keywords, +to_h+, and +with+, so each variant is a
    # plain class. It is frozen, and so are its +dup+, its +clone+, and a
    # +Marshal+ copy, as a +Data+ value's are. It compares by class and
    # fields, as rfd's derived +PartialEq+ does for MessageDialogResult;
    # rfd derives none for MessageButtons, whose variants compare the same
    # way, as any Ruby value object does. Private to the gem.
    module TupleVariant # :nodoc:
      # The variant's fields, in order, for Ruby's array patterns:
      # <tt>in MessageDialogResult::Custom[label]</tt>.
      def deconstruct
        @fields
      end

      # The variant's fields, in order, as #deconstruct gives them.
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
      # work as Hash keys.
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

      # Restores the fields +Marshal+ kept, and freezes the copy.
      #
      # [fields] Array of Strings.
      def marshal_load(fields)
        hold(*fields)
      end

      # Keeps each of +fields+, which must be Strings, as rfd's variants
      # hold Strings, and freezes the variant.
      private def hold(*fields)
        @fields = fields.map { |field| Rfd.__send__(:string, field) }.freeze
        freeze
      end

      # Keeps a copy frozen, as +dup+ and +clone+ keep a +Data+ value.
      private def initialize_copy(original)
        super
        freeze
      end
    end

    private_constant :TupleVariant
  end
end
