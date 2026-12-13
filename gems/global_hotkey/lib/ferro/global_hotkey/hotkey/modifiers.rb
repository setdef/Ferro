# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0 OR MIT
#++

module Ferro
  module GlobalHotkey
    module Hotkey
      #--
      # SPDX-SnippetBegin
      # SPDX-License-Identifier: MIT OR Apache-2.0
      # SPDX-SnippetCopyrightText: 2017 Pyfisch
      # SPDX-SnippetComment: Modifiers, its flags, and its docs from
      #   keyboard-types 0.8.3 src/modifiers.rs:1-55
      #++

      class Modifiers
        include Comparable

        private_class_method :new

        attr_reader :bits

        def initialize(bits) # :nodoc:
          @bits = GlobalHotkey.__send__(:u32, bits)
          freeze
        end

        class Flag < Data.define(:name, :value)
          include ByIdentity

          class << self
            def new(...)
              # @type var flag: Flag
              flag = super
              flag.__send__(:check_fields)
              # A Rust flag's name is a `&'static str`, which nothing changes.
              return flag if flag.name.frozen?

              # @type var frozen: Flag
              frozen = allocate
              frozen.__send__(:initialize, name: -flag.name, value: flag.value)
              frozen
            end
          end

          def with(**changes)
            # Flag::new takes a `&'static str` and a `B`, so a Rust call of
            # other types does not compile: new and with check each field.
            changed = super
            return changed if changed.equal?(self)

            self.class.new(changed.name, changed.value)
          end

          def is_named
            !name.empty?
          end

          def is_unnamed
            name.empty?
          end

          def debug
            Native.flag_debug(name, value.bits)
          end

          private def check_fields
            unless name.is_a?(String)
              named = [nil, true, false].include?(name) ? name.inspect : name.class
              raise TypeError, "wrong argument type #{named} (expected String)"
            end
            return if value.is_a?(Modifiers)

            named = [nil, true, false].include?(value) ? value.inspect : value.class
            raise TypeError, "wrong argument type #{named} (expected #{Modifiers})"
          end
        end

        ALT = new(0x01)

        ALT_GRAPH = new(0x2)

        CAPS_LOCK = new(0x4)

        CONTROL = new(0x8)

        FN = new(0x10)

        FN_LOCK = new(0x20)

        META = new(0x40)

        NUM_LOCK = new(0x80)

        SCROLL_LOCK = new(0x100)

        SHIFT = new(0x200)

        SYMBOL = new(0x400)

        SYMBOL_LOCK = new(0x800)

        HYPER = new(0x1000)

        SUPER = new(0x2000)

        FLAGS = Ractor.make_shareable([
          Flag.new("ALT", ALT),
          Flag.new("ALT_GRAPH", ALT_GRAPH),
          Flag.new("CAPS_LOCK", CAPS_LOCK),
          Flag.new("CONTROL", CONTROL),
          Flag.new("FN", FN),
          Flag.new("FN_LOCK", FN_LOCK),
          Flag.new("META", META),
          Flag.new("NUM_LOCK", NUM_LOCK),
          Flag.new("SCROLL_LOCK", SCROLL_LOCK),
          Flag.new("SHIFT", SHIFT),
          Flag.new("SYMBOL", SYMBOL),
          Flag.new("SYMBOL_LOCK", SYMBOL_LOCK),
          Flag.new("HYPER", HYPER),
          Flag.new("SUPER", SUPER),
        ])

        deprecate_constant :HYPER, :SUPER

        ALL = new(FLAGS.sum { |flag| flag.value.bits })
        private_constant :ALL

        class Iter < Enumerator
          private_class_method :new

          def initialize(source) # :nodoc:
            # A lambda rather than a block: Steep 2.1.0 fails on a block
            # given to super.
            super(&-> (flags) { walk(source, flags) })
          end

          private def walk(source, flags)
            names = source.iter_names
            names.each { |_name, flag| flags << flag }
            flags << names.remaining unless names.remaining.is_empty
          end

          private def initialize_copy(_source)
            raise TypeError, "can't copy #{self.class}: bitflags' Iter is not Clone"
          end
        end

        class IterDefinedNames < Enumerator
          private_class_method :new

          def initialize # :nodoc:
            super(&-> (pairs) { walk(pairs) })
          end

          private def walk(pairs)
            FLAGS.each { |flag| pairs << [flag.name, flag.value] if flag.is_named }
          end

          private def initialize_copy(_source)
            raise TypeError, "can't copy #{self.class}: bitflags' IterDefinedNames is not Clone"
          end
        end

        class IterEqualNames < Enumerator
          private_class_method :new

          def initialize(source) # :nodoc:
            super(&-> (names) { walk(source, names) })
          end

          private def walk(source, names)
            Modifiers.iter_defined_names.each { |name, flag| names << name if flag.bits == source.bits }
          end

          private def initialize_copy(_source)
            raise TypeError, "can't copy #{self.class}: bitflags' IterEqualNames is not Clone"
          end
        end

        class IterNames < Enumerator
          private_class_method :new

          attr_reader :remaining

          def initialize(source) # :nodoc:
            @remaining = source
            # A lambda rather than a block: Steep 2.1.0 fails on a block
            # given to super.
            super(&-> (pairs) { walk(source, pairs) })
          end

          private def initialize_copy(_source)
            raise TypeError, "can't copy #{self.class}: bitflags' IterNames is not Clone"
          end

          private def walk(source, pairs)
            @remaining = source
            FLAGS.each do |flag|
              break if @remaining.is_empty
              next if flag.is_unnamed

              bits = flag.value.bits
              next unless source.bits.allbits?(bits) && @remaining.bits.anybits?(bits)

              @remaining = Modifiers.from_bits_retain(@remaining.bits & ~bits)
              pairs << [flag.name, flag.value]
            end
          end
        end

        class << self
          def empty
            new(0)
          end

          def all
            new(ALL.bits)
          end

          def all_named
            from_bits_retain(FLAGS.select(&:is_named).sum { |flag| flag.value.bits })
          end

          def iter_defined_names
            IterDefinedNames.__send__(:new)
          end

          def default
            empty
          end

          def from_bits(bits)
            value = new(bits)
            value if value.bits.nobits?(~all.bits)
          end

          def from_bits_truncate(bits)
            new(new(bits).bits & all.bits)
          end

          def from_bits_retain(bits)
            new(bits)
          end

          def from_name(name)
            bits = Native.modifiers_from_name(name)
            new(bits) if bits
          end

          def from_iter(iterator)
            # The signature says Enumerable, which is what the check is for; the
            # check asks the object, so that a value that is not one is refused.
            raise TypeError, "wrong argument type #{iterator.class} (must respond to :each)" unless iterator.respond_to?(:each) # steep:ignore NoMethod

            # Each union answers a Modifiers, so the answer is made in the receiver.
            result = Modifiers.empty
            iterator.each { |flags| result = result.union(flags) }
            new(result.bits)
          end
        end

        def is_empty
          @bits.zero?
        end

        def is_all
          @bits.allbits?(Modifiers.all.bits)
        end

        def known_bits
          @bits & Modifiers.all.bits
        end

        def unknown_bits
          @bits & ~Modifiers.all.bits & 0xFFFF_FFFF
        end

        def contains_unknown_bits
          !unknown_bits.zero?
        end

        def contains(other)
          @bits.allbits?(bits_of(other))
        end

        def intersects(other)
          @bits.anybits?(bits_of(other))
        end

        def union(other)
          Modifiers.from_bits_retain(@bits | bits_of(other))
        end
        alias | union

        def intersection(other)
          Modifiers.from_bits_retain(@bits & bits_of(other))
        end
        alias & intersection

        def difference(other)
          Modifiers.from_bits_retain(@bits & ~bits_of(other))
        end
        alias - difference

        def symmetric_difference(other)
          Modifiers.from_bits_retain(@bits ^ bits_of(other))
        end
        alias ^ symmetric_difference

        def complement
          Modifiers.from_bits_retain(~@bits & Modifiers.all.bits)
        end
        alias ~ complement

        def iter
          Iter.__send__(:new, self)
        end

        def each(&block)
          return iter unless block

          iter.each(&block)
        end

        def iter_names
          IterNames.__send__(:new, self)
        end

        def iter_equal_names
          IterEqualNames.__send__(:new, self)
        end

        def shift
          contains(SHIFT)
        end

        def ctrl
          contains(CONTROL)
        end

        def alt
          contains(ALT)
        end

        def meta
          contains(META)
        end

        def <=>(other)
          @bits <=> other.bits if other.is_a?(Modifiers)
        end

        def max(other)
          Ordering.greater?(self, other, Modifiers) ? self : other
        end

        def min(other)
          Ordering.greater?(self, other, Modifiers) ? other : self
        end

        def dup
          self
        end

        def clone(freeze: true)
          raise ArgumentError, "can't unfreeze #{self.class}" if freeze == false

          self
        end

        def eql?(other)
          other.is_a?(Modifiers) && @bits == other.bits
        end

        def hash
          [Modifiers, @bits].hash
        end

        def debug
          Native.modifiers_debug(@bits)
        end

        private def bits_of(other)
          raise TypeError, "wrong argument type #{other.class} (expected #{Modifiers})" unless other.is_a?(Modifiers)

          other.bits
        end
      end

      #--
      # SPDX-SnippetEnd
      #++
    end
  end
end
