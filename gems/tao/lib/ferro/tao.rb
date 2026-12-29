# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0
#++

# The extension runs on the shared libraries of std, rb-sys, bytes, and
# magnus, which these gems put in the process.
require "ferro/std"
require "ferro/rb_sys"
require "ferro/bytes"
require "ferro/magnus"
require "ferro/dpi"
require_relative "tao/version"
require "ferro/tao/ferro_tao"

module Ferro
  module Tao
    Dpi = ::Ferro::Dpi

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
require_relative "tao/modifiers_state"
require_relative "tao/mouse_scroll_delta"
require_relative "tao/mouse_button"
require_relative "tao/touch_phase"
require_relative "tao/device_event"
require_relative "tao/event"
require_relative "tao/event_loop"
require_relative "tao/internal/data_members"

module Ferro
  module Tao
    DataMembers.resolve
    private_constant :DataMembers
  end
end
