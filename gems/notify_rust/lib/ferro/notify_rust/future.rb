# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "ferro/notify_rust/ferro_notify_rust"
require_relative "features"
require_relative "error"

# notify-rust's async methods exist on its XDG platforms with zbus, its z
# feature, and on macOS with preview-macos-un (src/notification.rs:547-580).
asynchronous = (Ferro::NotifyRust.const_get(:PLATFORM) == :linux && Ferro::NotifyRust::FEATURES.include?("z")) ||
  (Ferro::NotifyRust.const_get(:PLATFORM) == :macos && Ferro::NotifyRust::FEATURES.include?("preview-macos-un"))
return unless asynchronous

module Ferro
  module NotifyRust
    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: MIT OR Apache-2.0
    # SPDX-SnippetCopyrightText: 2017 Hendrik Sollich
    # SPDX-SnippetComment: the documentation of notify-rust 4.19.0's async
    #   methods, src/notification.rs:547-580, src/xdg/mod.rs:146-238
    #++

    class Future
      private_class_method :new

      def initialize(&work) # :nodoc:
        @work = work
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

        _ = @value
      end

      private def settle
        @value = @work.call
        @done = true
      rescue => e
        raise unless crate_error?(e)

        @error = e
        @done = true
      end

      private def crate_error?(error)
        error.is_a?(Error) || (NotifyRust.const_defined?(:MacOsError, false) && error.is_a?(NotifyRust.const_get(:MacOsError)))
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
