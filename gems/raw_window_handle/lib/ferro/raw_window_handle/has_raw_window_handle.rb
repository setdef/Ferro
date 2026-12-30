# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0 OR Zlib
#++

module Ferro
  module RawWindowHandle
    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: MIT OR Apache-2.0 OR Zlib
    # SPDX-SnippetCopyrightText: 2019 Osspial
    # SPDX-SnippetComment: the deprecated HasRawWindowHandle and its blanket
    #   impl from raw-window-handle 0.6.2 src/lib.rs:83-90
    #++

    module HasRawWindowHandle
      refine ::BasicObject do
        def raw_window_handle
          ::Kernel.warn("#{::Kernel.instance_method(:class).bind_call(self)}#raw_window_handle is deprecated: Use `HasWindowHandle` instead",
            uplevel: 1, category: :deprecated)
          ::Kernel.instance_method(:public_send).bind_call(self, :window_handle).as_raw
        end
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
