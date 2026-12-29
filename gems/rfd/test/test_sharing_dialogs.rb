# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"
require "through_another_gem"
require_relative "test_appkit_parent"
require_relative "test_async_file_dialog"
require_relative "test_enums"
require_relative "test_file_dialog"
require_relative "test_file_handle"
require_relative "test_future"
require_relative "test_handles"
require_relative "test_linux_dialogs"
require_relative "test_message_dialog"
require_relative "test_threads"

# The gem's tests of what reaches rfd, run again through another gem's
# extension (ThroughAnotherGem). A file that runs on one system alone defines
# its class there alone.

class TestAsyncFileDialogThroughAnotherGem < TestAsyncFileDialog
  include ThroughAnotherGem
end

class TestEnumsThroughAnotherGem < TestEnums
  include ThroughAnotherGem
end

class TestFileDialogThroughAnotherGem < TestFileDialog
  include ThroughAnotherGem
end

class TestFileHandleThroughAnotherGem < TestFileHandle
  include ThroughAnotherGem
end

class TestFutureThroughAnotherGem < TestFuture
  include ThroughAnotherGem

  # The method that a gem which takes a Future waits in, whose answer the
  # library then reads from the native future.
  private def native_wait
    :native_wait
  end
end

class TestHandlesThroughAnotherGem < TestHandles
  include ThroughAnotherGem
end

class TestMessageDialogThroughAnotherGem < TestMessageDialog
  include ThroughAnotherGem
end

if defined?(TestAppkitParent)
  class TestAppkitParentThroughAnotherGem < TestAppkitParent
    include ThroughAnotherGem
  end

  class TestThreadsThroughAnotherGem < TestThreads
    include ThroughAnotherGem
  end
end

if defined?(TestLinuxDialogs)
  class TestLinuxDialogsThroughAnotherGem < TestLinuxDialogs
    include ThroughAnotherGem
  end
end
