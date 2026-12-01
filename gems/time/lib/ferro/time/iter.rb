# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

module Ferro
  module Time
    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: MIT OR Apache-2.0
    # SPDX-SnippetCopyrightText: Jacob Pratt et al.
    # SPDX-SnippetComment: the iterators, their methods, and their docs from
    #   time 0.3.55 src/iter/*.rs
    #++

    module Iter
      module Frozen # :nodoc:
        private def check_frozen
          raise FrozenError.new("can't modify frozen #{self.class}: #{inspect}", receiver: self) if frozen?
        end
      end
      private_constant :Frozen

      class DateIter < Enumerator
        include Frozen

        def initialize(start, end_date)
          check_frozen
          @native = Native.date_iter_new(start, end_date)
          super(_ = -> { len }, &-> (dates) { walk(dates) })
        end

        def next
          check_frozen
          Native.date_iter_step(native, :next) || raise(StopIteration, "iteration reached an end")
        end

        def peek
          check_frozen
          Native.date_iter_step(native, :peek) || raise(StopIteration, "iteration reached an end")
        end

        def next_values
          [self.next]
        end

        def peek_values
          [peek]
        end

        def rewind
          check_frozen
          Native.date_iter_rewind(native)
          self
        end

        def next_back
          check_frozen
          Native.date_iter_step(native, :next_back)
        end

        def nth(n)
          check_frozen
          Native.date_iter_nth(native, :nth, n)
        end

        def nth_back(n)
          check_frozen
          Native.date_iter_nth(native, :nth_back, n)
        end

        def len
          Native.date_iter_count(native, :len)
        end

        def size_hint
          Native.date_iter_size_hint(native)
        end

        def count(*args, &block)
          return super if block || !args.empty?

          Native.date_iter_count(native, :count)
        end

        def last
          Native.date_iter_end(native, :last)
        end

        def max(*args, &block)
          return super unless Iter.__send__(:bare?, args, block)

          Native.date_iter_end(native, :max)
        end

        def min(*args, &block)
          return super unless Iter.__send__(:bare?, args, block)

          Native.date_iter_end(native, :min)
        end

        def is_sorted
          Native.date_iter_is_sorted(native)
        end

        def reverse_each
          return enum_for(:reverse_each) { len } unless block_given?

          copy = native.dup
          while (date = Native.date_iter_step(copy, :next_back))
            yield date
          end
          self
        end

        def ==(other)
          other.is_a?(DateIter) && Native.date_iter_eq(native, other.__send__(:native))
        end

        def debug
          Native.date_iter_debug(native)
        end

        private def walk(dates)
          copy = native.dup
          while (date = Native.date_iter_step(copy, :next))
            dates << date
          end
          self
        end

        private def enumerate
          Enumerator.instance_method(:initialize).bind_call(self, -> { len }, &-> (dates) { walk(dates) })
        end

        private def initialize_copy(source)
          super
          @native = source.__send__(:native).dup
          enumerate
        end

        private def _dump_data
          Native.date_iter_dump(native, self)
        end

        private def _load_data(snapshot)
          check_frozen
          @native = Native.date_iter_load(snapshot, self)
          enumerate
        end

        private def native
          @native || raise(ArgumentError, "uninitialized enumerator")
        end
      end

      class MonthIter < Enumerator
        include Frozen

        def initialize(start)
          check_frozen
          @native = Native.month_iter_new(Arguments.month(start))
          super(_ = Float::INFINITY, &-> (months) { walk(months) })
        end

        def rev
          Rev.__send__(:wrap, Native.month_iter_rev(native), true)
        end

        def next
          check_frozen
          Arguments.month_of(Native.month_iter_step(native, :next))
        end

        def peek
          check_frozen
          Arguments.month_of(Native.month_iter_step(native, :peek))
        end

        def next_values
          [self.next]
        end

        def peek_values
          [peek]
        end

        def rewind
          check_frozen
          Native.month_iter_rewind(native)
          self
        end

        def nth(n)
          check_frozen
          Arguments.month_of(Native.month_iter_nth(native, n))
        end

        def size_hint
          Native.month_iter_size_hint(native)
        end

        def count(*args, &block)
          return super if block || !args.empty?

          Native.month_iter_infinite(native, :count)
        end

        def last
          Native.month_iter_infinite(native, :last)
        end

        def all(f = nil, &block)
          test = Iter.__send__(:closure, f, block)
          Native.month_iter_test(native, :all) { |number| test.call(Arguments.month_of(number)) }
        end

        def any(f = nil, &block)
          test = Iter.__send__(:closure, f, block)
          Native.month_iter_test(native, :any) { |number| test.call(Arguments.month_of(number)) }
        end

        def max(*args, &block)
          return super unless Iter.__send__(:bare?, args, block)

          Arguments.month_of(Native.month_iter_ordered(native, :max))
        end

        def min(*args, &block)
          return super unless Iter.__send__(:bare?, args, block)

          Arguments.month_of(Native.month_iter_ordered(native, :min))
        end

        def is_sorted
          Native.month_iter_ordered(native, :is_sorted)
        end

        def ==(other)
          other.is_a?(MonthIter) && Native.month_iter_eq(native, other.__send__(:native))
        end

        def debug
          Native.month_iter_debug(native)
        end

        private def walk(months)
          copy = native.dup
          # Not Kernel#loop, which would swallow a StopIteration the block raises.
          while true
            months << Arguments.month_of(Native.month_iter_step(copy, :next))
          end
        end

        private def enumerate
          Enumerator.instance_method(:initialize).bind_call(self, Float::INFINITY, &-> (months) { walk(months) })
        end

        private def initialize_copy(source)
          super
          @native = source.__send__(:native).dup
          enumerate
        end

        private def _dump_data
          Native.month_iter_dump(native, self)
        end

        private def _load_data(snapshot)
          check_frozen
          @native = Native.month_iter_load(snapshot, self)
          enumerate
        end

        private def native
          @native || raise(ArgumentError, "uninitialized enumerator")
        end
      end

      class WeekdayIter < Enumerator
        include Frozen

        def initialize(start)
          check_frozen
          @native = Native.weekday_iter_new(Arguments.weekday(start))
          super(_ = Float::INFINITY, &-> (days) { walk(days) })
        end

        def rev
          Rev.__send__(:wrap, Native.weekday_iter_rev(native), false)
        end

        def next
          check_frozen
          Arguments.weekday_of(Native.weekday_iter_step(native, :next))
        end

        def peek
          check_frozen
          Arguments.weekday_of(Native.weekday_iter_step(native, :peek))
        end

        def next_values
          [self.next]
        end

        def peek_values
          [peek]
        end

        def rewind
          check_frozen
          Native.weekday_iter_rewind(native)
          self
        end

        def nth(n)
          check_frozen
          Arguments.weekday_of(Native.weekday_iter_nth(native, n))
        end

        def size_hint
          Native.weekday_iter_size_hint(native)
        end

        def count(*args, &block)
          return super if block || !args.empty?

          Native.weekday_iter_infinite(native, :count)
        end

        def last
          Native.weekday_iter_infinite(native, :last)
        end

        def all(f = nil, &block)
          test = Iter.__send__(:closure, f, block)
          Native.weekday_iter_test(native, :all) { |days| test.call(Arguments.weekday_of(days)) }
        end

        def any(f = nil, &block)
          test = Iter.__send__(:closure, f, block)
          Native.weekday_iter_test(native, :any) { |days| test.call(Arguments.weekday_of(days)) }
        end

        def ==(other)
          other.is_a?(WeekdayIter) && Native.weekday_iter_eq(native, other.__send__(:native))
        end

        def debug
          Native.weekday_iter_debug(native)
        end

        private def walk(days)
          copy = native.dup
          # Not Kernel#loop, which would swallow a StopIteration the block raises.
          while true
            days << Arguments.weekday_of(Native.weekday_iter_step(copy, :next))
          end
        end

        private def enumerate
          Enumerator.instance_method(:initialize).bind_call(self, Float::INFINITY, &-> (days) { walk(days) })
        end

        private def initialize_copy(source)
          super
          @native = source.__send__(:native).dup
          enumerate
        end

        private def _dump_data
          Native.weekday_iter_dump(native, self)
        end

        private def _load_data(snapshot)
          check_frozen
          @native = Native.weekday_iter_load(snapshot, self)
          enumerate
        end

        private def native
          @native || raise(ArgumentError, "uninitialized enumerator")
        end
      end

      class Rev < Enumerator
        include Frozen

        private_class_method :new

        class << self
          # No Rev of neither kind: dup and clone still copy one, through
          # Ruby's allocator and +initialize_copy+.
          undef_method :allocate

          private def wrap(native, months)
            (months ? Months : Weekdays).__send__(:new, native)
          end
        end

        def initialize(native) # :nodoc:
          @native = native
          super(_ = Float::INFINITY, &-> (items) { walk(items) })
        end

        def next
          check_frozen
          item(Native.rev_step(native, :next))
        end

        def peek
          check_frozen
          item(Native.rev_step(native, :peek))
        end

        def next_values
          [self.next]
        end

        def peek_values
          [peek]
        end

        def rewind
          check_frozen
          Native.rev_rewind(native)
          self
        end

        def nth(n)
          check_frozen
          item(Native.rev_nth(native, n))
        end

        def size_hint
          Native.rev_size_hint(native)
        end

        def count(*args, &block)
          return super if block || !args.empty?

          Native.rev_infinite(native, :count)
        end

        def last
          Native.rev_infinite(native, :last)
        end

        def all(f = nil, &block)
          test = Iter.__send__(:closure, f, block)
          Native.rev_test(native, :all) { |number| test.call(item(number)) }
        end

        def any(f = nil, &block)
          test = Iter.__send__(:closure, f, block)
          Native.rev_test(native, :any) { |number| test.call(item(number)) }
        end

        def ==(other)
          other.is_a?(Rev) && Native.rev_eq(native, other.__send__(:native))
        end

        def debug
          Native.rev_debug(native)
        end

        private def item(number)
          is_a?(Months) ? Arguments.month_of(number) : Arguments.weekday_of(number)
        end

        private def walk(items)
          copy = native.dup
          # Not Kernel#loop, which would swallow a StopIteration the block raises.
          while true
            items << item(Native.rev_step(copy, :next))
          end
        end

        private def enumerate
          Enumerator.instance_method(:initialize).bind_call(self, Float::INFINITY, &-> (items) { walk(items) })
        end

        private def initialize_copy(source)
          super
          @native = source.__send__(:native).dup
          enumerate
        end

        private def _dump_data
          Native.rev_dump(native, self)
        end

        private def _load_data(snapshot)
          check_frozen
          @native = Native.rev_load(snapshot, self)
          enumerate
        end

        private def native
          @native || raise(ArgumentError, "uninitialized enumerator")
        end

        class Months < Rev # :nodoc:
          def max(*args, &block)
            return super unless Iter.__send__(:bare?, args, block)

            Arguments.month_of(Native.rev_ordered(native, :max))
          end

          def min(*args, &block)
            return super unless Iter.__send__(:bare?, args, block)

            Arguments.month_of(Native.rev_ordered(native, :min))
          end

          def is_sorted
            Native.rev_ordered(native, :is_sorted)
          end
        end

        class Weekdays < Rev # :nodoc:
        end

        private_constant :Months, :Weekdays
      end

      class << self
        private def bare?(args, block)
          block.nil? && (args.empty? || args == [nil])
        end

        private def closure(f, block)
          raise ArgumentError, "give f or a block, not both" if f && block

          test = f || block
          raise ArgumentError, "give f or a block" if test.nil?
          raise TypeError, "wrong argument type #{test.class} (expected a callable)" unless test.respond_to?(:call)

          test
        end
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
