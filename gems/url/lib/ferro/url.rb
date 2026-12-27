# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

# The extension and url's shared library run on the shared library of std
# that ferro-std puts in the process, and on the ones of rb-sys, bytes, and
# magnus that ferro-rb_sys, ferro-bytes, and ferro-magnus put there. url's
# library takes idna, form_urlencoded, and percent-encoding from the libraries
# their gems put there, and macOS records in it the libraries of the crates
# below them, those with no code too.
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
require "ferro/percent_encoding"
require "ferro/form_urlencoded"
require "ferro/idna"
require_relative "url/version"

module Ferro
  module Url
    # Windows finds the DLL the extension imports, url's, only in a folder
    # added to its DLL search, so the extension's folder goes there before
    # Ruby loads the extension, by the means ferro-std uses for its own
    # (gems/url/docs/contributors/design.md, "Where the library is found").
    dll_folders = Ferro::Std.const_get(:DllFolders)
    dll_folders.for_this_process.add(
      dll_folders.native_folder(
        File.join(File.dirname(File.expand_path(__FILE__)), "url"), "ferro_url",
        $LOAD_PATH.resolve_feature_path("ferro/url/ferro_url")
      )
    )
  end
end

require "ferro/url/ferro_url"
require_relative "url/internal/arguments"
require_relative "url/internal/tuple_variant"
require_relative "url/internal/ordering"
require_relative "url/error"
require_relative "url/parse_error"
require_relative "url/syntax_violation"
require_relative "url/position"
require_relative "url/host"
require_relative "url/opaque_origin"
require_relative "url/origin"
require_relative "url/parse_options"
require_relative "url/url"
require_relative "url/path_segments_mut"
require_relative "url/url_query"

module Ferro
  #--
  # SPDX-SnippetBegin
  # SPDX-License-Identifier: MIT OR Apache-2.0
  # SPDX-SnippetCopyrightText: 2013-2025 The rust-url developers
  # SPDX-SnippetComment: the crate overview from url 2.5.9 src/lib.rs:9-128
  #++

  module Url
    FormUrlencoded = ::Ferro::FormUrlencoded

    private_constant :Native, :Arguments
  end

  #--
  # SPDX-SnippetEnd
  #++
end
