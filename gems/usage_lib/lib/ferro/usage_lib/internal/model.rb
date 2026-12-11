# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

module Ferro
  module UsageLib
    module Model # :nodoc: all
      module Frozen
        def dup
          self
        end

        def clone(freeze: nil)
          raise ArgumentError, "can't unfreeze #{self.class}" if freeze == false

          self
        end
      end

      module Owned
        class Snapshot
          def initialize(value)
            @value = value
            freeze
          end

          attr_reader :value

          def marshal_dump
            raise TypeError, "no _dump_data is defined for class #{@value.class}"
          end
        end

        private def _dump_data
          Ractor.make_shareable(Snapshot.new(_ = dup.freeze))
        end

        private def _load_data(snapshot)
          raise TypeError, "no implicit conversion of #{snapshot.class} into a #{self.class} snapshot" unless snapshot.is_a?(Snapshot)

          __send__(:initialize_copy, (_ = snapshot).value)
        end
      end

      module Positional
        def deconstruct
          @parts
        end

        def to_a
          deconstruct
        end

        def ==(other)
          other.instance_of?(self.class) && other.deconstruct == deconstruct
        end

        private def hold(*parts)
          @parts = parts.freeze
          freeze
        end
      end

      module HashByIdentity
        def eql?(other)
          equal?(other)
        end

        def hash
          Kernel.instance_method(:hash).bind_call(self)
        end
      end

      module ByIdentity
        include HashByIdentity

        def ==(other)
          equal?(other)
        end
      end

      module FieldlessEnum
        private def variants_in_order
          root = enum_class
          return (_ = root).__send__(:variants_in_order) unless root.equal?(self)

          @variants_in_order #: Array[Object]
        end

        private def variants(*names)
          @variants_in_order = names.map do |name|
            variant = allocate
            variant.__send__(:hold, name)
            const_set(name, variant)
          end.freeze
          private_class_method :new
        end

        private def enum_class
          return self if @variants_in_order

          (_ = superclass).__send__(:enum_class)
        end

        private def variant_named(name)
          _ = enum_class.const_get(name, false)
        end

        private def native_default
          variant_named(Native.enum_default(Arguments.path_of(enum_class)))
        end

        private def native_from_str(text)
          variant_named(Arguments.settle(Native.enum_from_str(Arguments.path_of(enum_class), Arguments.string(text))))
        end
      end

      module Variant
        include Frozen

        def name
          @name.to_s
        end

        def debug
          native(:debug)
        end

        private def hold(name)
          @name = name
          freeze
        end

        private def native(call)
          _ = Native.enum_call(Arguments.path_of(self.class), @name.to_s, call)
        end

        private def native_bool(call)
          _ = Native.enum_call(Arguments.path_of(self.class), @name.to_s, call)
        end
      end

      module Ordered
        include Comparable

        def <=>(other)
          return nil unless other.instance_of?(self.class)

          order = (_ = self.class).__send__(:variants_in_order)
          order.index(self) <=> order.index(other)
        end
      end
    end

    private_constant :Model
  end
end
