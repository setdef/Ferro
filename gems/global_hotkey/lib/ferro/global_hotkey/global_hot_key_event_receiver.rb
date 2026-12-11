# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0 OR MIT
#++

module Ferro
  module GlobalHotkey
    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: MIT OR Apache-2.0
    # SPDX-SnippetCopyrightText: 2019 The Crossbeam Project Developers
    # SPDX-SnippetComment: the Receiver methods and errors global-hotkey's
    #   GlobalHotKeyEventReceiver alias gives, and their docs, from
    #   crossbeam-channel 0.5.17 src/channel.rs:711-1158, src/err.rs:54-90,
    #   282-333
    #++

    class GlobalHotKeyEventReceiver
      private_class_method :new

      def initialize # :nodoc:
        freeze
      end

      def dup
        self.class.__send__(:new)
      end

      class Iter < Enumerator
        private_class_method :new

        def debug
          Native.receiver_iter_debug(:iter)
        end

        private def initialize_copy(_source)
          raise TypeError, "can't copy #{self.class}: crossbeam-channel's Iter is not Clone"
        end
      end

      class TryIter < Enumerator
        private_class_method :new

        def initialize(receiver) # :nodoc:
          @receiver = receiver
          # @type ivar @peeked: Array[GlobalHotKeyEvent]
          @peeked = []
          # A lambda rather than a block: Steep 2.1.0 fails on a block
          # given to super.
          super(&-> (events) { walk(events) })
        end

        def next
          # crossbeam's TryIter is not fused: each next reads the channel
          # again, where an Enumerator's next stays ended until rewind.
          return @peeked.shift unless @peeked.empty?

          read
        end

        def peek
          @peeked << read if @peeked.empty?
          @peeked.first
        end

        def next_values
          # Enumerator's next_values stays ended after StopIteration as its
          # next does; an event is one yielded value, so the Array of one.
          [self.next]
        end

        def peek_values
          [peek]
        end

        private def walk(events)
          events << @peeked.shift until @peeked.empty?
          # Kernel#loop would rescue a StopIteration the consumer's block
          # raises and end the enumeration silently.
          while true
            begin
              events << @receiver.try_recv
            rescue TryRecvError
              break
            end
          end
          nil
        end

        private def read
          @receiver.try_recv
        rescue TryRecvError
          raise StopIteration, "iteration reached an end"
        end

        def debug
          Native.receiver_iter_debug(:try_iter)
        end

        private def initialize_copy(_source)
          raise TypeError, "can't copy #{self.class}: crossbeam-channel's TryIter is not Clone"
        end
      end

      class IntoIter < Enumerator
        private_class_method :new

        def debug
          Native.receiver_iter_debug(:into_iter)
        end

        private def initialize_copy(_source)
          raise TypeError, "can't copy #{self.class}: crossbeam-channel's IntoIter is not Clone"
        end
      end

      class TryRecvError < StandardError
        def description
          warn("#{self.class}#description is deprecated: use the Display impl or to_string()", uplevel: 1, category: :deprecated)
          std_answers.first
        end

        def source
          std_answers[1]
        end

        private def std_answers
          Native.error_std(GlobalHotkey.__send__(:variant_path, self), nil)
        end

        class << self
          def from(error)
            unless error.is_a?(RecvError)
              raise TypeError, "wrong argument type #{error.class} (expected #{RecvError})"
            end

            Disconnected.new(Native.recv_error_into("try_recv"))
          end
        end

        def is_empty
          is_a?(Empty)
        end

        def is_disconnected
          is_a?(Disconnected)
        end

        def ==(other)
          other.instance_of?(self.class)
        end

        class Empty < TryRecvError
          def initialize(message = nil)
            super(message || Native.receive_error_text("TryRecvError::Empty"))
          end

          def debug
            Native.error_debug(GlobalHotkey.__send__(:variant_path, self), nil)
          end
        end

        class Disconnected < TryRecvError
          def initialize(message = nil)
            super(message || Native.receive_error_text("TryRecvError::Disconnected"))
          end

          def debug
            Native.error_debug(GlobalHotkey.__send__(:variant_path, self), nil)
          end
        end
      end

      class RecvError < StandardError
        def description
          warn("#{self.class}#description is deprecated: use the Display impl or to_string()", uplevel: 1, category: :deprecated)
          std_answers.first
        end

        def source
          std_answers[1]
        end

        private def std_answers
          Native.error_std(GlobalHotkey.__send__(:variant_path, self), nil)
        end

        def initialize(message = nil)
          super(message || Native.receive_error_text("RecvError"))
        end

        def ==(other)
          other.instance_of?(self.class)
        end

        def debug
          Native.error_debug(GlobalHotkey.__send__(:variant_path, self), nil)
        end
      end

      class RecvTimeoutError < StandardError
        def description
          warn("#{self.class}#description is deprecated: use the Display impl or to_string()", uplevel: 1, category: :deprecated)
          std_answers.first
        end

        def source
          std_answers[1]
        end

        private def std_answers
          Native.error_std(GlobalHotkey.__send__(:variant_path, self), nil)
        end

        class << self
          def from(error)
            unless error.is_a?(RecvError)
              raise TypeError, "wrong argument type #{error.class} (expected #{RecvError})"
            end

            Disconnected.new(Native.recv_error_into("recv_timeout"))
          end
        end

        def is_timeout
          is_a?(Timeout)
        end

        def is_disconnected
          is_a?(Disconnected)
        end

        def ==(other)
          other.instance_of?(self.class)
        end

        class Timeout < RecvTimeoutError
          def initialize(message = nil)
            super(message || Native.receive_error_text("RecvTimeoutError::Timeout"))
          end

          def debug
            Native.error_debug(GlobalHotkey.__send__(:variant_path, self), nil)
          end
        end

        class Disconnected < RecvTimeoutError
          def initialize(message = nil)
            super(message || Native.receive_error_text("RecvTimeoutError::Disconnected"))
          end

          def debug
            Native.error_debug(GlobalHotkey.__send__(:variant_path, self), nil)
          end
        end
      end

      def try_recv
        GlobalHotkey.__send__(:event, GlobalHotkey.__send__(:settle, Native.receiver_try_recv))
      end

      def recv
        GlobalHotkey.__send__(:event, GlobalHotkey.__send__(:settle, Native.receiver_recv(nil)))
      end

      def recv_timeout(timeout)
        raise TypeError, "can't convert #{timeout.nil? ? 'nil' : timeout.class} into Float" unless timeout.is_a?(Numeric)

        GlobalHotkey.__send__(:event, GlobalHotkey.__send__(:settle, Native.receiver_recv(timeout)))
      end

      def recv_deadline(deadline)
        raise TypeError, "can't convert #{deadline.nil? ? 'nil' : deadline.class} into Float" unless deadline.is_a?(Numeric)

        remaining = deadline - Process.clock_gettime(Process::CLOCK_MONOTONIC)
        GlobalHotkey.__send__(:event, GlobalHotkey.__send__(:settle, Native.receiver_recv_deadline(remaining)))
      end

      def iter
        Iter.__send__(:new) do |events|
          # Kernel#loop would rescue a StopIteration the consumer's block
          # raises and end the enumeration silently.
          while true
            events << recv
          end
        end
      end

      def each(&block)
        events = IntoIter.__send__(:new) do |yielder|
          # Kernel#loop would rescue a StopIteration the consumer's block
          # raises and end the enumeration silently.
          while true
            yielder << recv
          end
        end
        return events unless block

        events.each(&block)
      end

      def debug
        Native.receiver_debug
      end

      def try_iter
        TryIter.__send__(:new, self)
      end

      def is_empty
        Native.receiver_is_empty
      end

      def is_full
        Native.receiver_is_full
      end

      def len
        Native.receiver_len
      end

      def capacity
        Native.receiver_capacity
      end

      def same_channel(other)
        raise TypeError, "wrong argument type #{other.class} (expected #{GlobalHotKeyEventReceiver})" unless other.is_a?(GlobalHotKeyEventReceiver)

        true
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
