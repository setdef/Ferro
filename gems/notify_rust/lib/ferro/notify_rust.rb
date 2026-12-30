# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

# The extension and notify-rust's shared library run on the shared library of
# std that ferro-std puts in the process, and on those of rb-sys, bytes, magnus,
# and each crate notify-rust shares with another gem, which the gem of that crate puts there, each after
# the ones it is built on. The gem of a crate that only some systems use loads
# nothing on the others.
require "ferro/std"
require "ferro/rb_sys"
require "ferro/bytes"
require "ferro/magnus"
require "ferro/log"
require "ferro/bitflags"
require "ferro/cfg_if"
require "ferro/num_traits"
require "ferro/crossbeam_utils"
require "ferro/either"
require "ferro/smallvec"
require "ferro/image"
require "ferro/thiserror"
require "ferro/unicode_ident"
require "ferro/proc_macro2"
require "ferro/serde_core"
require "ferro/serde"
require "ferro/winnow"
require "ferro/libc"
require "ferro/time"
require "ferro/futures_core"
require "ferro/futures_io"
require "ferro/parking"
require "ferro/pin_project_lite"
require "ferro/rustix"
require "ferro/objc2"
require "ferro/block2"
require "ferro/dispatch2"
require "ferro/core_foundation_sys"
require "ferro/objc2_core_foundation"
require "ferro/objc2_foundation"
require "ferro/windows_link"
require "ferro/windows_core"
require "ferro/windows"
require "ferro/windows_version"
require_relative "notify_rust/version"
require_relative "notify_rust/internal/time_library"

module Ferro
  module NotifyRust
    dll_folders = Ferro::Std.const_get(:DllFolders)
    folder = dll_folders.native_folder(
      File.join(File.dirname(File.expand_path(__FILE__)), "notify_rust"), "ferro_notify_rust", $LOAD_PATH.resolve_feature_path("ferro/notify_rust/ferro_notify_rust")
    )
    TimeLibrary.check!(folder)
    # Windows finds the DLL the extension imports, notify-rust's, only in a
    # folder added to its DLL search, so the extension's folder goes there
    # before Ruby loads the extension, by the means ferro-std uses for its own
    # (gems/notify_rust/docs/contributors/design.md, "Where the library is
    # found").
    dll_folders.for_this_process.add(folder)
  end
end

require "ferro/notify_rust/ferro_notify_rust"
require_relative "notify_rust/features"
require_relative "notify_rust/error"
require_relative "notify_rust/internal/tuple_variant"
require_relative "notify_rust/internal/copy_value"
require_relative "notify_rust/internal/identity"
require_relative "notify_rust/internal/ordering"
require_relative "notify_rust/internal/data_members"
require_relative "notify_rust/internal/unit_variant"
require_relative "notify_rust/urgency"
require_relative "notify_rust/timeout"
require_relative "notify_rust/close_reason"
require_relative "notify_rust/notification_response"
require_relative "notify_rust/action_response"
require_relative "notify_rust/notification_id"
require_relative "notify_rust/hint"
require_relative "notify_rust/server_information"
require_relative "notify_rust/builder"
require_relative "notify_rust/notification"
require_relative "notify_rust/notification_handle"
require_relative "notify_rust/future"
require_relative "notify_rust/linux"
require_relative "notify_rust/zbus"
require_relative "notify_rust/linux_windows"
require_relative "notify_rust/windows"
require_relative "notify_rust/apple"
require_relative "notify_rust/apple_ns"
require_relative "notify_rust/user_notifications"

module Ferro
  #--
  # SPDX-SnippetBegin
  # SPDX-License-Identifier: MIT OR Apache-2.0
  # SPDX-SnippetCopyrightText: 2017 Hendrik Sollich
  # SPDX-SnippetComment: the crate overview from notify-rust 4.19.1
  #   src/lib.rs:1-141
  #++

  module NotifyRust
    private_constant :PLATFORM, :Native

    def self.string(value) # :nodoc:
      string = String.try_convert(value)
      raise TypeError, "no implicit conversion of #{value.nil? ? 'nil' : value.class} into String" unless string

      -string
    end
    private_class_method :string
  end

  #--
  # SPDX-SnippetEnd
  #++
end

module Ferro
  module NotifyRust
    DataMembers.resolve
    private_constant :DataMembers
  end
end
