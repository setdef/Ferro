# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0
#++

# The extension and kdl's shared library run on the shared libraries of std,
# rb-sys, bytes, magnus, and the crates kdl shares with other gems, which
# these gems put in the process. A build without v1 uses neither memchr nor
# once_cell.
require "ferro/std"
require "ferro/rb_sys"
require "ferro/bytes"
require "ferro/magnus"
require "ferro/memchr"
require "ferro/cfg_if"
require "ferro/once_cell"
require "ferro/num_traits"
require "ferro/serde_core"
require "ferro/serde"
require "ferro/unicode_width"
require "ferro/miette"
require_relative "kdl/version"

module Ferro
  module Kdl
    # Windows finds the DLL the extension imports, kdl's, only in a folder
    # added to its DLL search, so the extension's folder goes there before
    # Ruby loads the extension, by the means ferro-std uses for its own
    # (gems/kdl/docs/contributors/design.md, "Where the library is found").
    dll_folders = Ferro::Std.const_get(:DllFolders)
    dll_folders.for_this_process.add(
      dll_folders.native_folder(
        File.join(File.dirname(File.expand_path(__FILE__)), "kdl"), "ferro_kdl", $LOAD_PATH.resolve_feature_path("ferro/kdl/ferro_kdl")
      )
    )
  end
end

require "ferro/kdl/ferro_kdl"
require_relative "kdl/error"
require_relative "kdl/internal/identity"
require_relative "kdl/internal/data_members"
require_relative "kdl/kdl_diagnostic"
require_relative "kdl/kdl_error"
require_relative "kdl/internal/arguments"
require_relative "kdl/internal/diagnosis"
require_relative "kdl/internal/tuple_variant"
require_relative "kdl/kdl_value"
require_relative "kdl/kdl_identifier"
require_relative "kdl/node_key"
require_relative "kdl/internal/snapshot"
require_relative "kdl/internal/loan"
require_relative "kdl/internal/lending"
require_relative "kdl/internal/owned"
require_relative "kdl/internal/not_clone"
require_relative "kdl/format_config"
require_relative "kdl/format_config_builder"
require_relative "kdl/kdl_document_format"
require_relative "kdl/kdl_node_format"
require_relative "kdl/kdl_entry_format"
require_relative "kdl/kdl_document"
require_relative "kdl/kdl_node"
require_relative "kdl/entry_iter"
require_relative "kdl/children_iter"
require_relative "kdl/entry_iter_mut"
require_relative "kdl/children_iter_mut"
require_relative "kdl/kdl_entry"
require_relative "kdl/internal/model"
require_relative "kdl/de"
require_relative "kdl/internal/tokens"
require_relative "kdl/se"

module Ferro
  module Kdl
    FEATURES = Native.features.map(&:-@).freeze

    private_constant :Native, :Arguments
  end
end

# kdl's `v1` adds parse_v1 to the four types that parse, so only a build
# with it defines them (gems/kdl/docs/contributors/design.md, "Cargo
# features").
require_relative "kdl/v1" if Ferro::Kdl::FEATURES.include?("v1")

module Ferro
  module Kdl
    DataMembers.resolve
    private_constant :DataMembers
  end
end
