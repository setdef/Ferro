# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0
#++

module Ferro
  module Tao
    class Win32WindowHandle < Data.define(:hwnd, :hinstance)
    end

    class WindowsDisplayHandle < Data.define
    end

    class AppKitWindowHandle < Data.define(:window_number)
    end

    class AppKitDisplayHandle < Data.define
    end
  end
end
