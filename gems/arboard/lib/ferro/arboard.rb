# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require_relative "arboard/version"
require "ferro/arboard/ferro_arboard"
require_relative "arboard/error"
require_relative "arboard/internal/identity"
require_relative "arboard/internal/data_members"
require_relative "arboard/image_data"
require_relative "arboard/get"
require_relative "arboard/set"
require_relative "arboard/clear"
require_relative "arboard/clipboard"
require_relative "arboard/linux"
require_relative "arboard/apple"
require_relative "arboard/windows"

module Ferro
  module Arboard
    FEATURES = Native.features.map(&:-@).freeze

    private_constant :PLATFORM, :Native
  end
end

module Ferro
  module Arboard
    DataMembers.resolve
    private_constant :DataMembers
  end
end
