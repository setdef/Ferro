# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: Apache-2.0
#++

module Ferro
  module Kdl
    class Lending # :nodoc:
      def initialize(read, store, consumer)
        @read = read
        @store = store
        @consumer = consumer
        @position = 0
        @current = nil
        @at = 0
        @peeked = nil
        @ended = false
        @lock = Thread::Mutex.new
      end

      def next(iterator)
        moving(iterator) { advance || raise(StopIteration, "iteration reached an end") }
      end

      def peek(iterator)
        moving(iterator) do
          @peeked ||= @read.call(@position) || raise(StopIteration, "iteration reached an end")
        end
      end

      def walk(iterator, yielder)
        while (item = moving(iterator) { advance })
          giving(item) { yielder << item }
        end
        iterator
      end

      def taken(iterator)
        @lock.synchronize do
          live!(iterator)
          @peeked ? @position + 1 : @position
        end
      end

      def live!(iterator)
        raise IOError, "#{iterator.class} consumed by #{@consumer}" if @ended
      end

      def finish(failing)
        Thread.handle_interrupt(Object => :never) do # steep:ignore UnexpectedBlockGiven
          @lock.synchronize do
            @ended = true
            current = @current
            peeked = @peeked
            @current = @peeked = nil
            @store.call(@at, current, failing) if current
            @store.call(@position, peeked, failing) if peeked
          end
        end
      end

      private def moving(iterator, &)
        Thread.handle_interrupt(Object => :never) do # steep:ignore UnexpectedBlockGiven
          @lock.synchronize do
            live!(iterator)
            if iterator.frozen?
              raise FrozenError.new("can't modify frozen #{iterator.class}: #{iterator.inspect}", receiver: iterator)
            end

            yield
          end
        end
      end

      private def giving(item)
        outer = $!
        begin
          yield
        ensure
          release(item, !$!.equal?(outer))
        end
      end

      private def release(item, failing)
        Thread.handle_interrupt(Object => :never) do # steep:ignore UnexpectedBlockGiven
          @lock.synchronize do
            next unless (_ = @current).equal?(item)

            @current = nil
            @store.call(@at, item, failing)
          end
        end
      end

      private def settle
        item = @current
        return unless item

        @current = nil
        @store.call(@at, item, false)
        nil
      end

      private def advance
        settle
        item = @peeked || @read.call(@position)
        return unless item

        @peeked = nil
        @current = item
        @at = @position
        @position += 1
        item
      end
    end

    private_constant :Lending
  end
end
