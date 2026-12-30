# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0 OR Zlib
#++

require "ferro/raw_window_handle/ferro_raw_window_handle"

module Ferro
  module RawWindowHandle
    module CheckedWindowStruct # :nodoc:
      def initialize(**fields)
        super
        Native.check_window_struct(self)
      end
    end

    module CheckedDisplayStruct # :nodoc:
      def initialize(**fields)
        super
        Native.check_display_struct(self)
      end
    end

    private_constant :CheckedWindowStruct, :CheckedDisplayStruct
  end
end
