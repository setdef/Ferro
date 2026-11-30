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
        @done = false
        @value = nil
        @error = nil
      end

      def initialize_copy(_original) # :nodoc:
        raise TypeError, "allocator undefined for #{self.class}"
      end

      def value
        @lock.synchronize do
          raise IOError, "#{self.class} consumed by Future#value" if @consumed

          settle unless @done
          @consumed = true
        end
        error = @error
        raise error if error

        @value
      end

      private def settle
        tag, payload = @native.__send__(:native_value)
        case tag
        when :handle then @value = payload && FileHandle.from(payload)
        when :handles then @value = payload&.map { |path| FileHandle.from(path) }
        when :result then @value = MessageDialogResult.__send__(:from_native, payload)
        when :raise then @error = payload
        else @value = payload
        end
        @done = true
      end
    end
  end
end
