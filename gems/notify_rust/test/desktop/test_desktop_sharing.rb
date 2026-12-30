# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"
require "through_another_gem"
require_relative "test_handle_action_interrupt"
require_relative "test_handle_wait_interrupt"
require_relative "test_macos"
require_relative "test_user_notifications"
require_relative "test_windows"

# The gem's tests that show notifications on the session, or wait on them, run
# again through another gem's extension (ThroughAnotherGem), each on the system
# and in the build that defines its class.
%i[
  TestHandleActionInterrupt
  TestHandleWaitInterrupt
  TestMacOSNotifications
  TestUserNotificationsInABundle
  TestWindows
].each do |name|
  next unless Object.const_defined?(name)

  Object.const_set(:"#{name}ThroughAnotherGem", Class.new(Object.const_get(name)) { include ThroughAnotherGem })
end
