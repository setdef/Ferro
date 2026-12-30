# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0
#++

require "test_helper"
require "through_another_gem"
require_relative "test_buttons"
require_relative "test_event_loop"
require_relative "test_keyboard"
require_relative "test_keyboard_runs"
require_relative "test_modifiers_state"
require_relative "test_values"

# The gem's tests of what reaches tao, run again through another gem's
# extension (ThroughAnotherGem).

class TestButtonsThroughAnotherGem < TestButtons
  include ThroughAnotherGem
end

class TestEventLoopThroughAnotherGem < TestEventLoop
  include ThroughAnotherGem
end

class TestKeyboardThroughAnotherGem < TestKeyboard
  include ThroughAnotherGem
end

class TestKeyboardRunsThroughAnotherGem < TestKeyboardRuns
  include ThroughAnotherGem
end

class TestModifiersStateThroughAnotherGem < TestModifiersState
  include ThroughAnotherGem
end

class TestValuesThroughAnotherGem < TestValues
  include ThroughAnotherGem
end
