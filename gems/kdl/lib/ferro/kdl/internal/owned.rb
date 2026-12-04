# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: Apache-2.0
#++

module Ferro
  module Kdl
    module Owned # :nodoc:
      def self.seal(copy)
        case copy
        when ::Array then copy.each { |item| seal(item) }
        when Owned then (_ = copy).__send__(:native).freeze
        end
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

      private def lend_copy(method, read, write, &)
        writable!
        Native.lend(@native, borrower(method))
        copy = nil
        begin
          copy = read.call
        ensure
          Native.release(@native) if copy.nil?
        end
        copy.nil? ? nil : give(copy, write, &)
      end

      private def give(copy, write)
        outer = $!
        begin
          yield copy
        ensure
          give_back(copy, write, !$!.equal?(outer))
        end
      end

      private def give_back(copy, write, failing)
        write.call(copy)
      rescue TypeError, FrozenError
        Native.release(@native)
        raise unless failing
      ensure
        Owned.seal(_ = copy)
      end

      private def lend_value(method, read, write)
        writable!
        Native.lend(@native, borrower(method))
        stored = false
        begin
          present, value = read.call
          return nil unless present

          answer = yield value
          write.call(answer)
          stored = true
          answer
        ensure
          Native.release(@native) unless stored
        end
      end
    end

    private_constant :Owned
  end
end
