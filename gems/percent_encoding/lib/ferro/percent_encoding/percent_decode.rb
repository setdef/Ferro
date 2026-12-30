# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

module Ferro
  module PercentEncoding
    class PercentDecode < Enumerator
      private_class_method :new

      def initialize(native) # :nodoc:
        @start = native
        @native = Native.percent_decode_clone(native)
        @consumed_by = nil
        # A lambda rather than a block: Steep fails on a block given to
        # super (docs/contributors/design/gate.md, "The checks").
        super(&-> (bytes) { walk(bytes) })
      end

      def next
        modifiable!
        Native.percent_decode_next(@native) || raise(StopIteration, "iteration reached an end")
      end

      def peek
        unconsumed!
        Native.percent_decode_peek(@native) || raise(StopIteration, "iteration reached an end")
      end

      def next_values
        [self.next]
      end

      def peek_values
        [peek]
      end

      def rewind
        modifiable!
        @native = Native.percent_decode_clone(@start)
        self
      end

      def size_hint
        unconsumed!
        Native.percent_decode_size_hint(@native)
      end

      def to_s
        unconsumed!
        Native.percent_decode_bytes(@native)
      end

      def decode_utf8
        consume("decode_utf8") { Native.percent_decode_utf8(@native) }
      end

      def decode_utf8_lossy
        consume("decode_utf8_lossy") { Native.percent_decode_utf8_lossy(@native) }
      end

      def debug
        unconsumed!
        Native.percent_decode_debug(@native)
      end

      private def enumerate
        # Enumerator's initialize_copy shares the source's generator, whose
        # walks move the source, so each copy makes its own.
        Enumerator.instance_method(:initialize).bind_call(self, &-> (bytes) { walk(bytes) })
      end

      private def walk(bytes)
        modifiable!
        while (byte = Native.percent_decode_next(@native))
          bytes << byte
        end
      end

      private def consume(method)
        # The crate's decode_utf8 and decode_utf8_lossy take the iterator by
        # value, so the call uses it up whether it returns or raises; a
        # frozen one is not used up
        # (docs/contributors/design/translation.md, the consumed-value row).
        unconsumed!
        @consumed_by = method unless frozen?
        yield
      end

      private def unconsumed!
        raise IOError, "#{self.class} consumed by #{@consumed_by}" if @consumed_by
      end

      private def modifiable!
        unconsumed!
        # Rust's next takes the iterator by &mut, which a frozen receiver
        # refuses (docs/contributors/design/translation.md, the &mut self
        # row).
        raise FrozenError.new("can't modify frozen #{self.class}: #{inspect}", receiver: self) if frozen?
      end

      private def marshal_dump
        # Ruby 4.1 copies the object for another Ractor through these hooks;
        # the native iterators refuse Marshal themselves.
        unconsumed!
        [@start, @native]
      end

      private def marshal_load(state)
        start, native = state
        __send__(:initialize, start)
        @native = native
      end

      private def initialize_copy(source)
        super
        unconsumed!
        @native = Native.percent_decode_clone(@native)
        enumerate
      end
    end
  end
end
