# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT
#++

require "ferro/rfd/ferro_rfd"
require_relative "error"
require_relative "file_handle"
require_relative "message_dialog_result"

module Ferro
  module Rfd
    class Future
      private_class_method :new

      def initialize(native) # :nodoc:
        @native = native
        @lock = Thread::Mutex.new
        @consumed = false
      end

      def initialize_copy(_original) # :nodoc:
        raise TypeError, "allocator undefined for #{self.class}"
      end

      def freeze # :nodoc:
        # A Mutex cannot be shared between Ractors, so a frozen Future, which
        # Ractor.make_shareable makes by calling this, lets go of its lock.
        @lock = nil
        super
      end

      def value
        lock = @lock
        answer(lock ? lock.synchronize { await } : await)
      end

      private def await
        raise IOError, "#{self.class} consumed by Future#value" if @consumed

        # The native future keeps what rfd's future finished with and answers
        # it at every call, so an interrupt that discards this reply loses
        # nothing.
        @native.__send__(:native_value).tap { @consumed = true unless frozen? }
      end

      private def answer(outcome)
        case outcome
        in [:handle, path] then path && FileHandle.from(path)
        in [:handles, paths] then paths&.map { |path| FileHandle.from(path) }
        in [:result, result] then MessageDialogResult.__send__(:from_native, result)
        in [:raise, error] then raise error
        in [_, payload] then payload
        end
      end
    end
  end
end
