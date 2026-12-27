# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

# The extension and idna's shared library run on the shared library of std
# that ferro-std puts in the process, and on the ones of rb-sys, bytes, and
# magnus that ferro-rb_sys, ferro-bytes, and ferro-magnus put there. idna's
# library takes smallvec, utf8_iter, icu_properties, icu_collections,
# icu_provider, and zerovec from the libraries their gems put there, and
# macOS records in it the libraries of the crates below them, those with no
# code too.
require "ferro/std"
require "ferro/rb_sys"
require "ferro/bytes"
require "ferro/magnus"
require "ferro/smallvec"
require "ferro/stable_deref_trait"
require "ferro/zerofrom"
require "ferro/yoke"
require "ferro/zerovec"
require "ferro/tinystr"
require "ferro/litemap"
require "ferro/writeable"
require "ferro/zerotrie"
require "ferro/icu_locale_core"
require "ferro/potential_utf"
require "ferro/utf8_iter"
require "ferro/icu_collections"
require "ferro/icu_provider"
require "ferro/icu_properties_data"
require "ferro/icu_properties"
require_relative "idna/version"

module Ferro
  module Idna
    # Windows finds the DLL the extension imports, idna's, only in a folder
    # added to its DLL search, so the extension's folder goes there before
    # Ruby loads the extension, by the means ferro-std uses for its own
    # (gems/idna/docs/contributors/design.md, "Where the library is found").
    dll_folders = Ferro::Std.const_get(:DllFolders)
    dll_folders.for_this_process.add(
      dll_folders.native_folder(
        File.join(File.dirname(File.expand_path(__FILE__)), "idna"), "ferro_idna",
        $LOAD_PATH.resolve_feature_path("ferro/idna/ferro_idna")
      )
    )
  end
end

require "ferro/idna/ferro_idna"
require_relative "idna/error"
require_relative "idna/errors"
require_relative "idna/internal/arguments"
require_relative "idna/uts46"
require_relative "idna/punycode"
require_relative "idna/config"
require_relative "idna/idna"

module Ferro
  #--
  # SPDX-SnippetBegin
  # SPDX-License-Identifier: MIT OR Apache-2.0
  # SPDX-SnippetCopyrightText: 2013-2025 The rust-url developers
  # SPDX-SnippetComment: the crate overview and the crate-level functions'
  #   docs from idna 1.1.0 src/lib.rs:9-198
  #++

  module Idna
    private_constant :Native, :Arguments

    def self.domain_to_ascii_cow(domain, ascii_deny_list)
      Native.domain_to_ascii_cow(Arguments.bytes(domain), Arguments.deny_list(ascii_deny_list))
    end

    def self.domain_to_ascii_from_cow(domain, ascii_deny_list)
      Native.domain_to_ascii_from_cow(Arguments.bytes(domain), Arguments.deny_list(ascii_deny_list))
    end

    def self.domain_to_ascii(domain)
      Native.domain_to_ascii(domain)
    end

    def self.domain_to_ascii_strict(domain)
      Native.domain_to_ascii_strict(domain)
    end

    def self.domain_to_unicode(domain)
      Arguments.pair(Native.domain_to_unicode(domain))
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
