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

      class DateIter
        include Enumerable
        include Frozen

        def initialize(start, end_date)
          check_frozen
          Native.date_iter_initialize(self, start, end_date)
        end

        def next
          check_frozen
          Native.date_iter_step(self, :next)
        end

        def next_back
          check_frozen
          Native.date_iter_step(self, :next_back)
        end

        def nth(n)
          check_frozen
          Native.date_iter_nth(self, :nth, n)
        end

        def nth_back(n)
          check_frozen
          Native.date_iter_nth(self, :nth_back, n)
        end

        def len
          Native.date_iter_count(self, :len)
        end

        def size_hint
          Native.date_iter_size_hint(self)
        end

        def count(*args, &block)
          return super if block || !args.empty?

          Native.date_iter_count(self, :count)
        end

        def last
          Native.date_iter_end(self, :last)
        end

        def max(*args, &block)
          return super unless Iter.__send__(:bare?, args, block)

          Native.date_iter_end(self, :max)
        end

        def min(*args, &block)
          return super unless Iter.__send__(:bare?, args, block)

          Native.date_iter_end(self, :min)
        end

        def is_sorted
          Native.date_iter_is_sorted(self)
        end

        def each
          return enum_for(:each) { len } unless block_given?

          copy = dup
          while (date = copy.next)
            yield date
          end
          self
        end

        def reverse_each
          return enum_for(:reverse_each) { len } unless block_given?

          copy = dup
          while (date = copy.next_back)
            yield date
          end
          self
        end

        def ==(other)
          other.is_a?(DateIter) && Native.date_iter_eq(self, other)
        end

        def debug
          Native.date_iter_debug(self)
        end
      end

      class MonthIter
        include Enumerable
        include Frozen

        def initialize(start)
          check_frozen
          Native.month_iter_initialize(self, Arguments.month(start))
        end

        def rev
          Native.month_iter_rev(self)
        end

        def next
          check_frozen
          Arguments.month_of(Native.month_iter_next(self))
        end

        def nth(n)
          check_frozen
          Arguments.month_of(Native.month_iter_nth(self, n))
        end

        def size_hint
          Native.month_iter_size_hint(self)
        end

        def count(*args, &block)
          return super if block || !args.empty?

          Native.month_iter_infinite(self, :count)
        end

        def last
          Native.month_iter_infinite(self, :last)
        end

        def all(f = nil, &block)
          test = Iter.__send__(:closure, f, block)
          Native.month_iter_test(self, :all) { |number| test.call(Arguments.month_of(number)) }
        end

        def any(f = nil, &block)
          test = Iter.__send__(:closure, f, block)
          Native.month_iter_test(self, :any) { |number| test.call(Arguments.month_of(number)) }
        end

        def max(*args, &block)
          return super unless Iter.__send__(:bare?, args, block)

          Arguments.month_of(Native.month_iter_ordered(self, :max))
        end

        def min(*args, &block)
          return super unless Iter.__send__(:bare?, args, block)

          Arguments.month_of(Native.month_iter_ordered(self, :min))
        end

        def is_sorted
          Native.month_iter_ordered(self, :is_sorted)
        end

        def each
          return enum_for(:each) { _ = Float::INFINITY } unless block_given?

          copy = dup
          # Not Kernel#loop, which would swallow a StopIteration the block raises.
          while true
            yield copy.next
          end
          self # never reached: only the block's break leaves the loop, as a Rust for loop over a cycle
        end

        def ==(other)
          other.is_a?(MonthIter) && Native.month_iter_eq(self, other)
        end

        def debug
          Native.month_iter_debug(self)
        end
      end

      class WeekdayIter
        include Enumerable
        include Frozen

        def initialize(start)
          check_frozen
          Native.weekday_iter_initialize(self, Arguments.weekday(start))
        end

        def rev
          Native.weekday_iter_rev(self)
        end

        def next
          check_frozen
          Arguments.weekday_of(Native.weekday_iter_next(self))
        end

        def nth(n)
          check_frozen
          Arguments.weekday_of(Native.weekday_iter_nth(self, n))
        end

        def size_hint
          Native.weekday_iter_size_hint(self)
        end

        def count(*args, &block)
          return super if block || !args.empty?

          Native.weekday_iter_infinite(self, :count)
        end

        def last
          Native.weekday_iter_infinite(self, :last)
        end

        def all(f = nil, &block)
          test = Iter.__send__(:closure, f, block)
          Native.weekday_iter_test(self, :all) { |days| test.call(Arguments.weekday_of(days)) }
        end

        def any(f = nil, &block)
          test = Iter.__send__(:closure, f, block)
          Native.weekday_iter_test(self, :any) { |days| test.call(Arguments.weekday_of(days)) }
        end

        def each
          return enum_for(:each) { _ = Float::INFINITY } unless block_given?

          copy = dup
          # Not Kernel#loop, which would swallow a StopIteration the block raises.
          while true
            yield copy.next
          end
          self # never reached: only the block's break leaves the loop, as a Rust for loop over a cycle
        end

        def ==(other)
          other.is_a?(WeekdayIter) && Native.weekday_iter_eq(self, other)
        end

        def debug
          Native.weekday_iter_debug(self)
        end
      end

      class Rev
        include Enumerable
        include Frozen

        private_class_method :new

        class << self
          # No Rev of neither kind: dup and clone still copy one, through
          # Ruby's allocator and +initialize_copy+.
          undef_method :allocate
        end

        def next
          check_frozen
          item(Native.rev_next(self))
        end

        def nth(n)
          check_frozen
          item(Native.rev_nth(self, n))
        end

        def size_hint
          Native.rev_size_hint(self)
        end

        def count(*args, &block)
          return super if block || !args.empty?

          Native.rev_infinite(self, :count)
        end

        def last
          Native.rev_infinite(self, :last)
        end

        def all(f = nil, &block)
          test = Iter.__send__(:closure, f, block)
          Native.rev_test(self, :all) { |number| test.call(item(number)) }
        end

        def any(f = nil, &block)
          test = Iter.__send__(:closure, f, block)
          Native.rev_test(self, :any) { |number| test.call(item(number)) }
        end

        def each
          return enum_for(:each) { _ = Float::INFINITY } unless block_given?

          copy = dup
          # Not Kernel#loop, which would swallow a StopIteration the block raises.
          while true
            yield copy.next
          end
          self # never reached: only the block's break leaves the loop, as a Rust for loop over a cycle
        end

        def ==(other)
          other.is_a?(Rev) && Native.rev_eq(self, other)
        end

        def debug
          Native.rev_debug(self)
        end

        private def item(number)
          is_a?(Months) ? Arguments.month_of(number) : Arguments.weekday_of(number)
        end

        class Months < Rev # :nodoc:
          def max(*args, &block)
            return super unless Iter.__send__(:bare?, args, block)

            Arguments.month_of(Native.rev_ordered(self, :max))
          end

          def min(*args, &block)
            return super unless Iter.__send__(:bare?, args, block)

            Arguments.month_of(Native.rev_ordered(self, :min))
          end

          def is_sorted
            Native.rev_ordered(self, :is_sorted)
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
