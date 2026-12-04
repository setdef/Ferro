# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: Apache-2.0
#++

module Ferro
  module Kdl
    module Owned # :nodoc:
      def self.hold(copy)
        (_ = copy).__send__(:native).freeze if copy.is_a?(Owned)
      end

      def self.hold_all(items, kind)
        items.each { |item| Arguments.typed(kind, item) }
        items.freeze.each { |item| hold(item) }.map { |item| (_ = item).__send__(:native) }
      end

      def self.seal(copy)
        copy.each { |item| seal(item) } if copy.is_a?(::Array)
        copy.freeze
      end

      private def initialize_copy(source)
        super
        @native = source.__send__(:native).dup
      end

      private def initialize_clone(source, freeze: nil)
        super
        @native.freeze if freeze || (freeze.nil? && source.frozen?)
      end

      private def writable!
        raise FrozenError.new("can't modify frozen #{self.class}: #{inspect}", receiver: self) if frozen?
      end

      private def borrower(method)
        "#{self.class.inspect}##{method}"
      end

      private def on_loan(method, &)
        writable!
        Loan.during(@native, -> { Native.lend(@native, borrower(method)) }, &)
      end

      private def lend_copy(method, read, write, &)
        on_loan(method) do |loan|
          copy = read.call
          give(copy, -> (lent) { loan.finish { stored(write, lent) } }, &) if copy
        end
      end

      private def stored(write, copy)
        Owned.hold(_ = copy) unless (_ = copy).is_a?(::Array)
        write.call(copy)
        Owned.seal(_ = copy)
      end

      private def give(copy, store)
        outer = $!
        begin
          yield copy
        ensure
          give_back(copy, store, !$!.equal?(outer))
        end
      end

      private def give_back(copy, store, failing)
        writable!
        store.call(copy)
      rescue TypeError, FrozenError
        raise unless failing
      end

      private def lend_value(method, read, write)
        on_loan(method) do |loan|
          present, value = read.call
          next nil unless present

          answer = yield value
          loan.finish do
            writable!
            write.call(answer)
          end
          answer
        end
      end
    end

    private_constant :Owned
  end
end
