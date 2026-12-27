# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

# The extension and time's shared library run on the shared library of std
# that ferro-std puts in the process, and on the ones of rb-sys, bytes, and
# magnus that ferro-rb_sys, ferro-bytes, and ferro-magnus put there. time's
# library takes libc and proc-macro2 from the libraries their gems put there,
# and proc-macro2's takes unicode-ident from ferro-unicode_ident's.
require "ferro/std"
require "ferro/rb_sys"
require "ferro/bytes"
require "ferro/magnus"
require "ferro/unicode_ident"
require "ferro/proc_macro2"
require "ferro/libc"
require_relative "time/version"
require_relative "../../ext/ferro_time/features"

module Ferro
  module Time
    # Windows finds the DLL the extension imports, time's, only in a folder
    # added to its DLL search, so the extension's folder goes there before
    # Ruby loads the extension, by the means ferro-std uses for its own
    # (gems/time/docs/contributors/design.md, "Where the library is found").
    dll_folders = Ferro::Std.const_get(:DllFolders)
    dll_folders.for_this_process.add(
      dll_folders.native_folder(
        File.join(File.dirname(File.expand_path(__FILE__)), "time"), "ferro_time",
        $LOAD_PATH.resolve_feature_path("ferro/time/ferro_time")
      )
    )
  end
end

require "ferro/time/ferro_time"
require_relative "time/error"
require_relative "time/internal/identity"
require_relative "time/internal/ordering"
require_relative "time/internal/data_members"
require_relative "time/internal/arguments"
require_relative "time/month"
require_relative "time/weekday"
require_relative "time/signed_duration"
require_relative "time/utc_offset"
require_relative "time/date"
require_relative "time/time"
require_relative "time/plain_date_time"
require_relative "time/utc_date_time"
require_relative "time/offset_date_time"
require_relative "time/timestamp"
require_relative "time/iter"
require_relative "time/unit"
require_relative "time/convert"
require_relative "time/format_description"
require_relative "time/format_description/format_description_v3"
require_relative "time/internal/format_description/tuple_variant"
require_relative "time/format_description/modifier"
require_relative "time/format_description/component"
require_relative "time/format_description/format_item"
require_relative "time/format_description/slice_conversions"
require_relative "time/format_description/well_known"
require_relative "time/format_description/well_known/iso8601/config"
require_relative "time/format_description/well_known/iso8601"
require_relative "time/parsing"
require_relative "time/util"
require_relative "time/ext"
require_relative "time/system_time_arithmetic"
require_relative "time/macros"

module Ferro
  #--
  # SPDX-SnippetBegin
  # SPDX-License-Identifier: MIT OR Apache-2.0
  # SPDX-SnippetCopyrightText: Jacob Pratt et al.
  # SPDX-SnippetComment: the crate overview and the type aliases' docs from
  #   time 0.3.55 src/lib.rs
  #++

  module Time
    private_constant :Native, :Arguments

    FEATURES = Native.features.map(&:-@).freeze

    PrimitiveDateTime = PlainDateTime

    Duration = SignedDuration
  end

  #--
  # SPDX-SnippetEnd
  #++
end

module Ferro
  module Time
    DataMembers.resolve
    private_constant :DataMembers
  end
end
