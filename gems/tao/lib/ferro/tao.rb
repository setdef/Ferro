# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0
#++

# The extension and tao's shared library run on the shared libraries of std, rb-sys, bytes, magnus,
# and the crates tao shares with other gems, which these gems put in the
# process. On a system where a crate isn't used, its gem loads nothing.
require "ferro/std"
require "ferro/rb_sys"
require "ferro/bytes"
require "ferro/magnus"
require "ferro/percent_encoding"
require "ferro/form_urlencoded"
require "ferro/stable_deref_trait"
require "ferro/writeable"
require "ferro/zerofrom"
require "ferro/libc"
require "ferro/smallvec"
require "ferro/bitflags"
require "ferro/cfg_if"
require "ferro/log"
require "ferro/once_cell"
require "ferro/crossbeam_utils"
require "ferro/crossbeam_channel"
require "ferro/pin_project_lite"
require "ferro/futures_core"
require "ferro/windows_link"
require "ferro/windows_core"
require "ferro/futures_io"
require "ferro/parking"
require "ferro/windows_version"
require "ferro/windows"
require "ferro/parking_lot"
require "ferro/litemap"
require "ferro/yoke"
require "ferro/utf8_iter"
require "ferro/icu_properties_data"
require "ferro/zerovec"
require "ferro/zerotrie"
require "ferro/tinystr"
require "ferro/potential_utf"
require "ferro/memchr"
require "ferro/icu_locale_core"
require "ferro/icu_collections"
require "ferro/icu_provider"
require "ferro/icu_properties"
require "ferro/objc2"
require "ferro/block2"
require "ferro/dispatch2"
require "ferro/objc2_core_foundation"
require "ferro/objc2_foundation"
require "ferro/objc2_core_graphics"
require "ferro/objc2_uniform_type_identifiers"
require "ferro/objc2_app_kit"
require "ferro/core_foundation_sys"
require "ferro/raw_window_handle"
require "ferro/dpi"
require "ferro/idna"
require "ferro/url"
require_relative "tao/version"

module Ferro
  module Tao
    # Windows finds the DLL the extension imports, tao's, only in a folder
    # added to its DLL search, so the extension's folder goes there before
    # Ruby loads the extension, by the means ferro-std uses for its own
    # (gems/tao/docs/contributors/design.md, "Where the library is found").
    dll_folders = Ferro::Std.const_get(:DllFolders)
    dll_folders.for_this_process.add(
      dll_folders.native_folder(
        File.join(File.dirname(File.expand_path(__FILE__)), "tao"), "ferro_tao", $LOAD_PATH.resolve_feature_path("ferro/tao/ferro_tao")
      )
    )
  end
end

require "ferro/tao/ferro_tao"

module Ferro
  module Tao
    Dpi = ::Ferro::Dpi

    Rwh06 = ::Ferro::RawWindowHandle

    private_constant :Native
  end
end

require_relative "tao/internal/kept"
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
