# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"
require "through_another_gem"
require_relative "test_debug"
require_relative "test_linux"
require_relative "test_out_of_memory"

# The gem's tests of what reaches arboard and leaves the desktop alone, run
# again through another gem's extension (ThroughAnotherGem). A file that runs
# on one system alone defines its class there alone.

class TestDebugThroughAnotherGem < TestDebug
  include ThroughAnotherGem
end

class TestOutOfMemoryThroughAnotherGem < TestOutOfMemory
  include ThroughAnotherGem
end

if defined?(TestLinux)
  class TestLinuxThroughAnotherGem < TestLinux
    include ThroughAnotherGem
  end
end
