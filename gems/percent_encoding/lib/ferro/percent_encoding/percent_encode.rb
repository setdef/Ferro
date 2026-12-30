# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

module Ferro
  module PercentEncoding
    class PercentEncode < Enumerator
      private_class_method :new

      def initialize(native) # :nodoc:
        @start = native
        @native = Native.percent_encode_clone(native)
        # A lambda rather than a block: Steep fails on a block given to
        # super (docs/contributors/design/gate.md, "The checks").
        super(&-> (slices) { walk(slices) })
      end

      def next
        modifiable!
        Native.percent_encode_next(@native) || raise(StopIteration, "iteration reached an end")
      end

      def peek
        Native.percent_encode_peek(@native) || raise(StopIteration, "iteration reached an end")
      end

      def next_values
        [self.next]
      end

      def peek_values
        [peek]
      end

      def rewind
        modifiable!
        @native = Native.percent_encode_clone(@start)
        self
      end

      def size_hint
        Native.percent_encode_size_hint(@native)
      end

      def to_s
        Native.percent_encode_to_s(@native)
      end

      def debug
        Native.percent_encode_debug(@native)
      end

      def ==(other)
        other.is_a?(PercentEncode) && Native.percent_encode_equal(@native, other.native)
      end

      attr_reader :native # :nodoc:
      protected :native

      private def enumerate
        # Enumerator's initialize_copy shares the source's generator, whose
        # walks move the source, so each copy makes its own.
        Enumerator.instance_method(:initialize).bind_call(self, &-> (slices) { walk(slices) })
      end

      private def walk(slices)
        modifiable!
        while (slice = Native.percent_encode_next(@native))
          slices << slice
        end
      end

      private def modifiable!
        # Rust's next takes the iterator by &mut, which a frozen receiver
        # refuses (docs/contributors/design/translation.md, the &mut self
        # row).
        raise FrozenError.new("can't modify frozen #{self.class}: #{inspect}", receiver: self) if frozen?
      end

      private def marshal_dump
        # Ruby 4.1 copies the object for another Ractor through these hooks;
        # the native iterators refuse Marshal themselves.
        [@start, @native]
      end

      private def marshal_load(state)
        start, native = state
        __send__(:initialize, start)
        @native = native
      end

      private def initialize_copy(source)
        super
        @native = Native.percent_encode_clone(source.native)
        enumerate
      end
    end
  end
end
