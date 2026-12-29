# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"
require "through_another_gem"
require_relative "test_gtk_dialogs"
require_relative "test_macos_dialogs"
require_relative "test_windows_dialogs"

# The gem's tests of real dialogs, run again through another gem's extension
# (ThroughAnotherGem), each on the system or for the build that defines its
# class.

if defined?(TestMacosDialogs)
  class TestMacosDialogsThroughAnotherGem < TestMacosDialogs
    include ThroughAnotherGem
  end
end

if defined?(TestWindowsDialogs)
  class TestWindowsDialogsThroughAnotherGem < TestWindowsDialogs
    include ThroughAnotherGem
  end
end

if defined?(TestGtkDialogs)
  class TestGtkDialogsThroughAnotherGem < TestGtkDialogs
    include ThroughAnotherGem
  end
end
