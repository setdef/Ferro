# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

module Ferro
  module FormUrlencoded
    class Loan # :nodoc:
      def initialize
        @mutex = Thread::Mutex.new
      end

      def taken?
        @mutex.owned?
      end

      def take
        # A trap handler cannot wait for a Mutex, so a free loan is taken
        # without waiting.
        @mutex.lock unless @mutex.try_lock
        yield
      ensure
        @mutex.unlock if @mutex.owned?
      end
    end
  end
end
