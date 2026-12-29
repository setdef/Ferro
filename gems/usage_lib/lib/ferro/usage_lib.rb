# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

# The extension and usage-lib's shared library run on the shared libraries of
# std, rb-sys, bytes, magnus, and the crates usage-lib shares with other gems,
# which these gems put in the process. Only a build with validation uses libc,
# and only one with markdown bitflags.
require "ferro/std"
require "ferro/rb_sys"
require "ferro/bytes"
require "ferro/magnus"
require "ferro/libc"
require "ferro/memchr"
require "ferro/regex"
require "ferro/bitflags"
require "ferro/either"
require "ferro/cfg_if"
require "ferro/log"
require "ferro/num_traits"
require "ferro/serde_core"
require "ferro/thiserror"
require "ferro/serde"
require "ferro/winnow"
require "ferro/unicode_width"
require "ferro/miette"
require_relative "usage_lib/version"

module Ferro
  module UsageLib
    # Windows finds the DLL the extension imports, usage-lib's, only in a folder
    # added to its DLL search, so the extension's folder goes there before
    # Ruby loads the extension, by the means ferro-std uses for its own
    # (gems/usage_lib/docs/contributors/design.md, "Where the library is found").
    dll_folders = Ferro::Std.const_get(:DllFolders)
    dll_folders.for_this_process.add(
      dll_folders.native_folder(
        File.join(File.dirname(File.expand_path(__FILE__)), "usage_lib"), "ferro_usage_lib", $LOAD_PATH.resolve_feature_path("ferro/usage_lib/ferro_usage_lib")
      )
    )
  end
end

require "ferro/usage_lib/ferro_usage_lib"

module Ferro
  module UsageLib
    FEATURES = Native.features.map(&:-@).freeze
  end
end

require_relative "usage_lib/internal/arguments"
require_relative "usage_lib/internal/data_members"
require_relative "usage_lib/internal/ordering"
require_relative "usage_lib/internal/diagnosis"
require_relative "usage_lib/error"
require_relative "usage_lib/miette"
require_relative "usage_lib/internal/model"
require_relative "usage_lib/spec"
require_relative "usage_lib/spec/admonition"
require_relative "usage_lib/spec/arg"
require_relative "usage_lib/spec/flag"
require_relative "usage_lib/spec/choices"
require_relative "usage_lib/spec/clause"
require_relative "usage_lib/spec/complete"
require_relative "usage_lib/spec/effect"
require_relative "usage_lib/spec/env"
require_relative "usage_lib/spec/exit_code"
require_relative "usage_lib/spec/group"
require_relative "usage_lib/spec/mount"
require_relative "usage_lib/spec/output"
require_relative "usage_lib/spec/unknown_env"
require_relative "usage_lib/spec/unknown_flags"
require_relative "usage_lib/spec/view"
require_relative "usage_lib/spec/flagset"
require_relative "usage_lib/spec/data_types"
require_relative "usage_lib/spec/config_type"
require_relative "usage_lib/spec/config"
require_relative "usage_lib/spec/cmd"
require_relative "usage_lib/spec/builder"
require_relative "usage_lib/warn"
require_relative "usage_lib/parse"
# usage has its help, Markdown, and man page renderers, and the error its
# template engine raises, only with the features that build them
# (gems/usage_lib/docs/contributors/design.md, "Cargo features").
if Ferro::UsageLib::FEATURES.include?("cli-help")
  require_relative "usage_lib/tera_error"
  require_relative "usage_lib/docs"
end
require_relative "usage_lib/docs/markdown" if Ferro::UsageLib::FEATURES.include?("markdown")
require_relative "usage_lib/docs/manpage" if Ferro::UsageLib::FEATURES.include?("manpage")
require_relative "usage_lib/help_template"
require_relative "usage_lib/sh"
require_relative "usage_lib/complete"
require_relative "usage_lib/sdk"
require_relative "usage_lib/go"
require_relative "usage_lib/internal/macros"

module Ferro
  module UsageLib
    private_constant :Native, :Arguments
  end
end

module Ferro
  module UsageLib
    DataMembers.resolve
    private_constant :DataMembers
  end
end
