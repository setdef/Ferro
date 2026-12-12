# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0
#++

require_relative "tao/version"
require "ferro/tao/ferro_tao"

module Ferro
  module Tao
    private_constant :Native
  end
end

require_relative "tao/error"
require_relative "tao/control_flow"
require_relative "tao/start_cause"
require_relative "tao/element_state"
require_relative "tao/device_id"
require_relative "tao/native_key_code"
require_relative "tao/key_code"
require_relative "tao/raw_key_event"
require_relative "tao/device_event"
require_relative "tao/window_id"
require_relative "tao/window_event"
require_relative "tao/event"
require_relative "tao/event_loop"
require_relative "tao/dpi"
require_relative "tao/os_error"
require_relative "tao/window"
require_relative "tao/window_handles"
require_relative "tao/internal/data_members"

module Ferro
  module Tao
    DataMembers.resolve
    private_constant :DataMembers
  end
end
