# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT
#++

module Ferro
  module Usage
    # What the spec model's classes share
    # (doc/contributors/design/gems/usage-lib.md, "The spec model"). Private to
    # the gem.
    module Model # :nodoc:
      # The methods of a frozen class that holds one of usage's values: a
      # copy of it cannot be told from it, so +dup+ and +clone+ answer the
      # object itself.
      module Frozen
        # The object itself.
        def dup
          self
        end

        # The object itself; <tt>freeze: false</tt> raises +ArgumentError+,
        # since the object cannot be unfrozen.
        def clone(freeze: nil)
          raise ArgumentError, "can't unfreeze #{self.class}" if freeze == false

          self
        end
      end

      # The methods of a class whose objects own one of usage's values
      # (doc/contributors/design/gems/usage-lib.md, "Owned values"). +dup+ and
      # +clone+ copy the value through the native +initialize_copy+, as usage's
      # +Clone+ does. Ruby 4.0 copies an unfrozen object for another Ractor the
      # same way; Ruby 4.1 copies one only through the Marshal hooks below,
      # around a frozen snapshot Ruby hands to the other Ractor as it is.
      module Owned
        # What an object hands another Ractor on Ruby 4.1: a frozen copy,
        # shareable, which the receiver copies again into an object of its
        # own. usage gives its values no serialized form, so Marshal still
        # refuses one in the words it used before the hooks.
        class Snapshot
          # [value] a frozen copy of the object.
          def initialize(value)
            @value = value
            freeze
          end

          # The frozen copy.
          attr_reader :value

          # Refuses Marshal, which reaches here from Owned#_dump_data, with
          # the +TypeError+ Ruby raised before the class had the hook.
          def marshal_dump
            raise TypeError, "no _dump_data is defined for class #{@value.class}"
          end
        end

        # Ruby 4.1's hook for copying the object to another Ractor.
        private def _dump_data
          Ractor.make_shareable(Snapshot.new(_ = dup.freeze))
        end

        # Copies +snapshot+, from #_dump_data, into this object, which the
        # receiving Ractor allocated, as +initialize_copy+ does.
        private def _load_data(snapshot)
          raise TypeError, "no implicit conversion of #{snapshot.class} into a #{self.class} snapshot" unless snapshot.is_a?(Snapshot)

          __send__(:initialize_copy, (_ = snapshot).value)
        end
      end

      # The methods of a tuple variant this gem defines in Ruby: its parts
      # by position, which #deconstruct and #to_a give back, as Rust's
      # pattern binds them, and comparison by class and parts, as Rust's
      # derived +PartialEq+ compares.
      module Positional
        # The parts, in order.
        def deconstruct
          @parts
        end

        # As #deconstruct.
        def to_a
          deconstruct
        end

        # Whether +other+ is the same variant with equal parts.
        def ==(other)
          other.instance_of?(self.class) && other.deconstruct == deconstruct
        end
        alias eql? ==

        # A hash code that agrees with #eql?.
        def hash
          [self.class, *@parts].hash
        end

        # Keeps +parts+ and freezes the variant.
        private def hold(*parts)
          @parts = parts.freeze
          freeze
        end
      end

      # A fieldless enum of usage's: a class whose variants are its frozen
      # constants, in Rust's order. The class extends this module and names
      # its variants with #variants.
      module FieldlessEnum
        # The variants, in Rust's order.
        def variants_in_order
          @variants_in_order ||= [] #: Array[Object]
        end

        # Defines a frozen constant for each of +names+, in order.
        private def variants(*names)
          @variants_in_order = names.map do |name|
            variant = allocate
            variant.__send__(:hold, name)
            const_set(name, variant)
          end.freeze
          private_class_method :new
        end

        # The variant usage's +Default+ gives.
        private def native_default
          const_get(Native.enum_default(Arguments.path_of(self)), false)
        end

        # The variant whose word usage's +FromStr+ reads in +text+, or
        # Error::EnumParseError.
        private def native_from_str(text)
          const_get(Arguments.settle(Native.enum_from_str(Arguments.path_of(self), Arguments.string(text))), false)
        end
      end

      # The instance methods of a fieldless enum's variants.
      module Variant
        include Frozen

        # The variant's name, as Rust names it.
        def name
          @name.to_s
        end

        # usage's derived +Debug+ text for the variant: its name. +inspect+
        # stays Ruby's.
        def debug
          native(:debug)
        end

        # Keeps +name+ and freezes the variant.
        private def hold(name)
          @name = name
          freeze
        end

        # The text the native layer's +call+ gives for this variant.
        private def native(call)
          _ = Native.enum_call(Arguments.path_of(self.class), @name.to_s, call)
        end

        # The answer, +true+ or +false+, of the native layer's +call+.
        private def native_bool(call)
          _ = Native.enum_call(Arguments.path_of(self.class), @name.to_s, call)
        end
      end

      # The order of an enum Rust derives +Ord+ for: its variants' order.
      module Ordered
        include Comparable

        # Compares by the variants' order in Rust, as the derived +Ord+
        # does; +nil+ for a value of another class.
        def <=>(other)
          return nil unless other.instance_of?(self.class)

          order = (_ = self.class).variants_in_order
          order.index(self) <=> order.index(other)
        end
      end
    end

    private_constant :Model
  end
end
