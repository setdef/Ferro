# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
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

      # Pressed modifier keys.
      #
      # Modifier keys like Shift and Control alter the character value and
      # are used in keyboard shortcuts. A shortcut holds a set of them, and
      # a set of on-off flags is easy to get wrong as a bare Integer: which
      # bit is Alt, and which bits mean nothing at all?
      #
      # This value is that set, as keyboard-types defines it after the W3C
      # specification (https://w3c.github.io/uievents-key/#keys-modifier).
      # Use the constants to match for combinations of the modifier keys,
      # and combine them with <tt>|</tt>. A hotkey uses only ALT, SHIFT,
      # CONTROL, and META; HotKey.new turns the deprecated SUPER into META.
      #
      # The methods are the ones bitflags gives keyboard-types' type, with
      # the same names and meanings. A Modifiers is frozen, so the methods
      # that change a Rust value in place (+insert+, +remove+, +toggle+,
      # +set+, +truncate+, and +clear+) are not here: <tt>|</tt>,
      # <tt>-</tt>, <tt>^</tt>, from_bits_truncate, and empty return the
      # same result as a new value. <tt>|=</tt> and the other assignment
      # operators work, since Ruby rewrites <tt>mods |= SHIFT</tt> to
      # <tt>mods = mods | SHIFT</tt>, which is what Rust's does to a
      # +Copy+ value. Rust's <tt>!flags</tt> is <tt>~flags</tt>, since
      # Ruby's <tt>!</tt> answers true or false.
      #
      # Mirrors keyboard-types' +Modifiers+ (<tt>src/modifiers.rs:8-55</tt>)
      # and the methods bitflags 2.13.2 generates for it
      # (<tt>src/public.rs</tt>).
      #
      # === Examples
      #
      #   mods = Ferro::GlobalHotkey::Hotkey::Modifiers
      #   both = mods::SHIFT | mods::CONTROL
      #   both.contains(mods::SHIFT) # => true
      #   both.debug # => "Modifiers(CONTROL | SHIFT)"
      #   (both - mods::SHIFT) == mods::CONTROL # => true
      #   mods.from_bits(0x8) # => mods::CONTROL
      class Modifiers
        include Comparable

        private_class_method :new

        # The flags as an Integer, a +u32+.
        #
        # === Example
        #
        #   Ferro::GlobalHotkey::Hotkey::Modifiers::SHIFT.bits # => 512
        attr_reader :bits

        # Creates the value holding +bits+.
        #
        # [bits] Integer, a +u32+; anything else raises +RangeError+ or
        #   +TypeError+.
        def initialize(bits)
          @bits = Native.u32(bits)
          freeze
        end

        # A defined flag, named or unnamed: bitflags' +Flag+ for
        # Modifiers (bitflags 2.13.2 <tt>src/traits.rs:13-62</tt>), which
        # is generic over the flags type. Modifiers::FLAGS lists them.
        #
        # === Example
        #
        #   flag = Ferro::GlobalHotkey::Hotkey::Modifiers::FLAGS.first
        #   [flag.name, flag.is_named] # => ["ALT", true]
        class Flag < Data.define(:name, :value)
          # Whether the flag is named: its name is not empty. Mirrors
          # <tt>Flag::is_named</tt>.
          #
          # === Example
          #
          #   Ferro::GlobalHotkey::Hotkey::Modifiers::FLAGS.first.is_named # => true
          def is_named
            !name.empty?
          end

          # Whether the flag is unnamed: its name is empty. Mirrors
          # <tt>Flag::is_unnamed</tt>.
          #
          # === Example
          #
          #   Ferro::GlobalHotkey::Hotkey::Modifiers::FLAGS.first.is_unnamed # => false
          def is_unnamed
            name.empty?
          end

          # bitflags' derived +Debug+ text for the flag, formatted by Rust:
          # <tt>Flag { name: "ALT", value: Modifiers(ALT) }</tt>
          # (<tt>src/traits.rs:13</tt>). +inspect+ stays Data's.
          #
          # === Example
          #
          #   Ferro::GlobalHotkey::Hotkey::Modifiers::FLAGS.first.debug
          #   # => "Flag { name: \"ALT\", value: Modifiers(ALT) }"
          def debug
            flag = value
            raise TypeError, "wrong argument type #{flag.class} (expected #{Modifiers})" unless flag.is_a?(Modifiers)

            Native.flag_debug(name, flag.bits)
          end
        end

        # An Alt key, or Option on a Mac.
        ALT = new(0x01)

        # The AltGr key.
        ALT_GRAPH = new(0x2)

        # Caps Lock, when it is on.
        CAPS_LOCK = new(0x4)

        # A Control key.
        CONTROL = new(0x8)

        # The Fn key.
        FN = new(0x10)

        # Fn Lock, when it is on.
        FN_LOCK = new(0x20)

        # A Meta key: Command on a Mac, the Windows key on Windows, often
        # called Super on Linux.
        META = new(0x40)

        # Num Lock, when it is on.
        NUM_LOCK = new(0x80)

        # Scroll Lock, when it is on.
        SCROLL_LOCK = new(0x100)

        # A Shift key.
        SHIFT = new(0x200)

        # The Symbol key.
        SYMBOL = new(0x400)

        # Symbol Lock, when it is on.
        SYMBOL_LOCK = new(0x800)

        # Hyper. Deprecated: marked as legacy in the spec, use META instead.
        # Bound because Tauri re-exports Modifiers whole, but not part of
        # the documented API (doc/contributors/design/translation.md).
        HYPER = new(0x1000) # :nodoc:

        # Super. Deprecated: marked as legacy in the spec, use META instead.
        # Bound because Tauri re-exports Modifiers whole, but not part of
        # the documented API.
        SUPER = new(0x2000) # :nodoc:

        # Every flag keyboard-types defines, in declaration order, as
        # bitflags' <tt>Flags::FLAGS</tt> lists them
        # (bitflags 2.13.2 <tt>src/traits.rs:134</tt>). All fourteen are
        # named.
        #
        # === Example
        #
        #   Ferro::GlobalHotkey::Hotkey::Modifiers::FLAGS.first.name # => "ALT"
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

        # Every known flag, computed once and frozen, which Modifiers.all
        # returns.
        ALL = new(FLAGS.sum { |flag| flag.value.bits })
        private_constant :ALL

        class << self
          # No flags. Mirrors bitflags' +empty+.
          #
          # === Example
          #
          #   Ferro::GlobalHotkey::Hotkey::Modifiers.empty.bits # => 0
          def empty
            new(0)
          end

          # Every known flag. Mirrors bitflags' +all+.
          #
          # === Example
          #
          #   Ferro::GlobalHotkey::Hotkey::Modifiers.all.bits # => 16383
          def all
            ALL
          end

          # Every named flag, which is every flag here. Mirrors bitflags'
          # <tt>Flags::all_named</tt> (<tt>src/traits.rs:155-165</tt>).
          #
          # === Example
          #
          #   Ferro::GlobalHotkey::Hotkey::Modifiers.all_named == Ferro::GlobalHotkey::Hotkey::Modifiers.all # => true
          def all_named
            from_bits_retain(FLAGS.select(&:is_named).sum { |flag| flag.value.bits })
          end

          # An Enumerator over each named flag in FLAGS, in declaration
          # order, as a name and its value. Mirrors bitflags'
          # <tt>Flags::iter_defined_names</tt>
          # (bitflags 2.13.2 <tt>src/traits.rs:243-246</tt>,
          # <tt>src/iter.rs:153-182</tt>), which returns an iterator.
          #
          # === Example
          #
          #   Ferro::GlobalHotkey::Hotkey::Modifiers.iter_defined_names.first # => ["ALT", Modifiers::ALT]
          def iter_defined_names
            Enumerator.new do |pairs|
              FLAGS.each { |flag| pairs << [flag.name, flag.value] if flag.is_named }
            end
          end

          # No flags, keyboard-types' derived +Default+.
          #
          # === Example
          #
          #   Ferro::GlobalHotkey::Hotkey::Modifiers.default == Ferro::GlobalHotkey::Hotkey::Modifiers.empty # => true
          def default
            empty
          end

          # The value for +bits+, or +nil+ if any bit names no flag.
          # Mirrors bitflags' +from_bits+.
          #
          # === Example
          #
          #   Ferro::GlobalHotkey::Hotkey::Modifiers.from_bits(0x10000) # => nil
          def from_bits(bits)
            value = new(bits)
            value if value.bits.nobits?(~all.bits)
          end

          # The value for +bits+, dropping any bit that names no flag.
          # Mirrors bitflags' +from_bits_truncate+.
          #
          # === Example
          #
          #   Ferro::GlobalHotkey::Hotkey::Modifiers.from_bits_truncate(0x10008).bits # => 8
          def from_bits_truncate(bits)
            new(new(bits).bits & all.bits)
          end

          # The value for +bits+, keeping every bit, known or not. Mirrors
          # bitflags' +from_bits_retain+.
          #
          # === Example
          #
          #   Ferro::GlobalHotkey::Hotkey::Modifiers.from_bits_retain(0x10008).bits # => 65544
          def from_bits_retain(bits)
            new(bits)
          end

          # The flag named exactly +name+, such as <tt>"SHIFT"</tt>, or
          # +nil+. Mirrors bitflags' +from_name+.
          #
          # === Example
          #
          #   Ferro::GlobalHotkey::Hotkey::Modifiers.from_name("SHIFT") # => Modifiers::SHIFT
          def from_name(name)
            bits = Native.modifiers_from_name(name)
            new(bits) if bits
          end
        end

        # Whether no flag is set. Mirrors bitflags' +is_empty+.
        #
        # === Example
        #
        #   Ferro::GlobalHotkey::Hotkey::Modifiers.empty.is_empty # => true
        def is_empty
          @bits.zero?
        end

        # Whether every known flag is set. Mirrors bitflags' +is_all+.
        #
        # === Example
        #
        #   Ferro::GlobalHotkey::Hotkey::Modifiers.all.is_all # => true
        def is_all
          @bits.allbits?(Modifiers.all.bits)
        end

        # The bits set here that name a flag. Mirrors bitflags'
        # <tt>Flags::known_bits</tt> (<tt>src/traits.rs:167-170</tt>).
        #
        # === Example
        #
        #   Ferro::GlobalHotkey::Hotkey::Modifiers.from_bits_retain(0x10200).known_bits # => 512
        def known_bits
          @bits & Modifiers.all.bits
        end

        # The bits set here that name no flag. Mirrors bitflags'
        # <tt>Flags::unknown_bits</tt> (<tt>src/traits.rs:172-175</tt>).
        #
        # === Example
        #
        #   Ferro::GlobalHotkey::Hotkey::Modifiers.from_bits_retain(0x10200).unknown_bits # => 65536
        def unknown_bits
          @bits & ~Modifiers.all.bits & 0xFFFF_FFFF
        end

        # Whether any bit is set that names no flag. Mirrors bitflags'
        # <tt>Flags::contains_unknown_bits</tt> (<tt>src/traits.rs:177-180</tt>).
        #
        # === Example
        #
        #   Ferro::GlobalHotkey::Hotkey::Modifiers.from_bits_retain(0x10000).contains_unknown_bits # => true
        def contains_unknown_bits
          !unknown_bits.zero?
        end

        # Whether every flag in +other+ is set here. Mirrors bitflags'
        # +contains+.
        #
        # [other] Modifiers.
        #
        # === Example
        #
        #   (mods::SHIFT | mods::ALT).contains(mods::SHIFT) # => true
        def contains(other)
          @bits.allbits?(bits_of(other))
        end

        # Whether any flag in +other+ is set here. Mirrors bitflags'
        # +intersects+.
        #
        # [other] Modifiers.
        #
        # === Example
        #
        #   mods::SHIFT.intersects(mods::SHIFT | mods::ALT) # => true
        def intersects(other)
          @bits.anybits?(bits_of(other))
        end

        # The flags set here or in +other+. Mirrors bitflags' +union+ and
        # <tt>BitOr</tt>.
        #
        # [other] Modifiers.
        #
        # === Example
        #
        #   (mods::SHIFT | mods::ALT).bits # => 513
        def union(other)
          Modifiers.from_bits_retain(@bits | bits_of(other))
        end
        alias | union

        # The flags set both here and in +other+. Mirrors bitflags'
        # +intersection+ and <tt>BitAnd</tt>.
        #
        # [other] Modifiers.
        #
        # === Example
        #
        #   ((mods::SHIFT | mods::ALT) & mods::ALT) == mods::ALT # => true
        def intersection(other)
          Modifiers.from_bits_retain(@bits & bits_of(other))
        end
        alias & intersection

        # The flags set here and not in +other+. Mirrors bitflags'
        # +difference+ and <tt>Sub</tt>.
        #
        # [other] Modifiers.
        #
        # === Example
        #
        #   ((mods::SHIFT | mods::ALT) - mods::ALT) == mods::SHIFT # => true
        def difference(other)
          Modifiers.from_bits_retain(@bits & ~bits_of(other))
        end
        alias - difference

        # The flags set in exactly one of this and +other+. Mirrors
        # bitflags' +symmetric_difference+ and <tt>BitXor</tt>.
        #
        # [other] Modifiers.
        #
        # === Example
        #
        #   ((mods::SHIFT | mods::ALT) ^ mods::ALT) == mods::SHIFT # => true
        def symmetric_difference(other)
          Modifiers.from_bits_retain(@bits ^ bits_of(other))
        end
        alias ^ symmetric_difference

        # Every known flag not set here; bits that name no flag are
        # dropped. Mirrors bitflags' +complement+ and <tt>Not</tt>, Rust's
        # <tt>!flags</tt>.
        #
        # === Example
        #
        #   (~mods::all).is_empty # => true
        def complement
          Modifiers.from_bits_retain(~@bits & Modifiers.all.bits)
        end
        alias ~ complement

        # An Enumerator over each flag set here, as a Modifiers, in
        # declaration order, then the bits that name no flag, if any, as
        # one more. Mirrors bitflags' +iter+, which returns an iterator.
        #
        # === Example
        #
        #   (mods::SHIFT | mods::ALT).iter.to_a # => [mods::ALT, mods::SHIFT]
        def iter
          Enumerator.new do |flags|
            named, remaining = names_and_remaining
            named.each { |_name, flag| flags << flag }
            flags << Modifiers.from_bits_retain(remaining) unless remaining.zero?
          end
        end

        # Yields each flag iter yields; without a block, returns iter's
        # Enumerator. Mirrors bitflags' +IntoIterator+ for the flags type
        # (bitflags 2.13.2 <tt>src/public.rs:326-335</tt>), whose iterator
        # is +iter+'s.
        #
        # === Example
        #
        #   (mods::SHIFT | mods::ALT).each { |flag| p flag.debug }
        def each(&block)
          return iter unless block

          iter.each(&block)
        end

        # An Enumerator over each flag set here with its name, in
        # declaration order. Bits that name no flag are left out. Mirrors
        # bitflags' +iter_names+, which returns an iterator.
        #
        # === Example
        #
        #   (mods::SHIFT | mods::ALT).iter_names.to_a # => [["ALT", mods::ALT], ["SHIFT", mods::SHIFT]]
        def iter_names
          Enumerator.new do |pairs|
            names_and_remaining.first.each { |pair| pairs << pair }
          end
        end

        # An Enumerator over the name of each named flag whose bits are
        # exactly this value's, in declaration order: one name for a single
        # flag, none for a combination. Mirrors bitflags'
        # <tt>Flags::iter_equal_names</tt>
        # (bitflags 2.13.2 <tt>src/traits.rs:248-255</tt>,
        # <tt>src/iter.rs:184-214</tt>), which returns an iterator.
        #
        # === Example
        #
        #   mods::SHIFT.iter_equal_names.to_a # => ["SHIFT"]
        #   (mods::SHIFT | mods::ALT).iter_equal_names.to_a # => []
        def iter_equal_names
          Enumerator.new do |names|
            Modifiers.iter_defined_names.each { |name, flag| names << name if flag.bits == bits }
          end
        end

        # Whether a Shift key is pressed. Mirrors keyboard-types'
        # <tt>Modifiers::shift</tt>.
        #
        # === Example
        #
        #   mods::SHIFT.shift # => true
        def shift
          contains(SHIFT)
        end

        # Whether a Control key is pressed. Mirrors keyboard-types'
        # <tt>Modifiers::ctrl</tt>.
        #
        # === Example
        #
        #   mods::CONTROL.ctrl # => true
        def ctrl
          contains(CONTROL)
        end

        # Whether an Alt key is pressed. Mirrors keyboard-types'
        # <tt>Modifiers::alt</tt>.
        #
        # === Example
        #
        #   mods::ALT.alt # => true
        def alt
          contains(ALT)
        end

        # Whether a Meta key is pressed. Mirrors keyboard-types'
        # <tt>Modifiers::meta</tt>.
        #
        # === Example
        #
        #   mods::META.meta # => true
        def meta
          contains(META)
        end

        # Orders by bits, as keyboard-types derives +Ord+; +nil+ for
        # anything but a Modifiers.
        #
        # [other] Object.
        #
        # === Example
        #
        #   mods::ALT < mods::SHIFT # => true
        def <=>(other)
          @bits <=> other.bits if other.is_a?(Modifiers)
        end

        # The value itself. keyboard-types derives +Copy+ for Modifiers
        # (<tt>src/modifiers.rs:13</tt>), so a Rust copy equals its
        # original. This value is frozen, so a copy would be the same value,
        # as Ruby answers for an Integer, and one that Object#dup made would
        # be a second, unfrozen object, which no Ractor may share.
        #
        # === Example
        #
        #   mods::SHIFT.dup.equal?(mods::SHIFT) # => true
        def dup
          self
        end

        # The value itself, as #dup is. Asking for an unfrozen clone raises
        # +ArgumentError+, as it does for an Integer, since every Modifiers is
        # frozen.
        #
        # [freeze] +true+, +false+, or +nil+, as Object#clone takes it.
        #
        # === Example
        #
        #   mods::SHIFT.clone.equal?(mods::SHIFT) # => true
        def clone(freeze: true)
          raise ArgumentError, "can't unfreeze #{self.class}" if freeze == false

          self
        end

        # Whether +other+ is a Modifiers with the same bits, for Hash keys.
        #
        # [other] Object.
        #
        # === Example
        #
        #   { mods::SHIFT => :shift }.key?(mods.from_name("SHIFT")) # => true
        def eql?(other)
          other.is_a?(Modifiers) && @bits == other.bits
        end

        # A hash of the bits, so equal values are one Hash key.
        #
        # === Example
        #
        #   mods::SHIFT.hash == mods.from_bits(0x200).hash # => true
        def hash
          [Modifiers, @bits].hash
        end

        # bitflags' +Debug+ text, formatted by Rust:
        # <tt>Modifiers(CONTROL | SHIFT)</tt>, <tt>Modifiers(0x0)</tt> when
        # empty, and unknown bits in hex. +inspect+ stays Ruby's.
        #
        # === Example
        #
        #   Ferro::GlobalHotkey::Hotkey::Modifiers::SHIFT.debug # => "Modifiers(SHIFT)"
        def debug
          Native.modifiers_debug(@bits)
        end

        # bitflags' name iterator (bitflags 2.13.2 <tt>src/iter.rs</tt>): a
        # flag is yielded when all its bits are set here and some are not
        # yet covered by an earlier flag; what no flag covers remains.
        private def names_and_remaining
          remaining = @bits
          # @type var named: Array[[String, Modifiers]]
          named = FLAGS.filter_map do |flag|
            bits = flag.value.bits
            next unless @bits.allbits?(bits) && remaining.anybits?(bits)

            remaining &= ~bits
            [flag.name, flag.value]
          end
          [named, remaining]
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
