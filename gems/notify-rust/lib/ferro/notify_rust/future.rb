# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "ferro/notify_rust/ferro_notify_rust"
require_relative "features"
require_relative "error"

# notify-rust's async methods exist on its XDG platforms, and on macOS
# with preview-macos-un (src/notification.rs:547-580).
asynchronous = Ferro::NotifyRust.const_get(:PLATFORM) == :linux ||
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

    # A notification's answer, or its handle, that arrives later.
    #
    # notify-rust's async methods return Rust futures, values that finish
    # while your program does something else and that you +await+. Ruby
    # has no futures to await.
    #
    # This object holds the work a Rust future would do. As a Rust future
    # does nothing until polled, the work starts when you call #value,
    # which waits for it, as <tt>.await</tt> does, and returns its result.
    # Methods that return one: on Linux, Builder#show_async,
    # Builder#show_async_at_bus, NotificationHandle#close_async, and
    # NotificationHandle#wait_for_action_async; on macOS, in a build with
    # notify-rust's +preview-macos-un+ feature, Builder#show_async,
    # NotificationHandle#update_async, NotificationHandle#close_async,
    # NotifyRust.request_auth, and NotifyRust.get_notification_settings.
    # Defined only there.
    #
    # <tt>.await</tt> takes a Rust future, so a Future works once: the
    # #value that returns its result, or raises the Error it finished with,
    # uses it up, and any later #value raises +IOError+, as a closed IO
    # does. The Rust compiler rejects a second +await+ on the same
    # future, and Ruby has no compiler to do that, so the Future raises
    # when you try. One thread waits at a time; another waiting on the
    # same Future gets that +IOError+ once the first has the result. Waiting releases Ruby's global VM lock, and an
    # interrupt (Ctrl-C, <tt>Thread#raise</tt>, +Timeout+) ends the wait
    # and drops the work, as dropping a Rust future does, without using the
    # Future up: call #value again to start the work again. A Rust future
    # is not +Clone+, so neither is this.
    #
    # Mirrors the <tt>impl Future</tt> notify-rust's async methods return
    # (<tt>src/notification.rs:547-565</tt>, <tt>:574-580</tt>,
    # <tt>src/xdg/mod.rs:146-238</tt>,
    # <tt>src/macos/unusernotifications.rs:90-107</tt>).
    #
    # === Example
    #
    #   future = Ferro::NotifyRust::Notification.new.summary("Hi").show_async
    #   handle = future.value
    class Future
      private_class_method :new

      # Holds +work+, which runs when #value first runs.
      #
      # [work] the block to run.
      def initialize(&work)
        @work = work
        @lock = Thread::Mutex.new
        @consumed = false
        @done = false
        @value = nil
        @error = nil
      end

      # Raises +TypeError+: a Rust future is not +Clone+, so a copy that
      # shared the work would answer a second time. Ruby words it as it
      # does for +Thread+, which has no allocator either.
      def initialize_copy(_original)
        raise TypeError, "allocator undefined for #{self.class}"
      end

      # Runs the work and returns what it returned: a NotificationHandle
      # from Builder#show_async, +nil+ from the handle's async methods,
      # and on macOS +true+ or +false+ from NotifyRust.request_auth and
      # NotificationSettings from NotifyRust.get_notification_settings.
      # Raises the Error, or on macOS the MacOsError, it raised. Either
      # uses the Future up: a later call raises +IOError+.
      #
      # === Example
      #
      #   handle = Ferro::NotifyRust::Notification.new.summary("Hi").show_async.value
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

      # Runs the work once and keeps its outcome, a value or the error the
      # crate returned. An interrupt is not an outcome: it propagates, and
      # the work runs again next time.
      private def settle
        @value = @work.call
        @done = true
      rescue => e
        raise unless crate_error?(e)

        @error = e
        @done = true
      end

      # Whether +error+ stands for an error the crate returned: an Error,
      # or on macOS with +preview-macos-un+ a MacOsError.
      private def crate_error?(error)
        error.is_a?(Error) || (NotifyRust.const_defined?(:MacOsError, false) && error.is_a?(NotifyRust.const_get(:MacOsError)))
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
