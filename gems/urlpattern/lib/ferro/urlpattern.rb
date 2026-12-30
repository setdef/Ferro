# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

# The extension and urlpattern's shared library run on the shared library of
# std that ferro-std puts in the process, and on the ones of rb-sys, bytes,
# and magnus that ferro-rb_sys, ferro-bytes, and ferro-magnus put there.
# urlpattern's library takes url, regex, icu_properties, serde, and serde_core
# from the libraries their gems put there, and macOS records in it the libraries
# of the crates below them, those with no code too.
require "ferro/std"
require "ferro/rb_sys"
require "ferro/bytes"
require "ferro/magnus"
require "ferro/serde_core"
require "ferro/serde"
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
require "ferro/memchr"
require "ferro/regex"
require "ferro/url"
require_relative "urlpattern/version"

module Ferro
  module Urlpattern
    # Windows finds the DLL the extension imports, urlpattern's, only in a
    # folder added to its DLL search, so the extension's folder goes there
    # before Ruby loads the extension, by the means ferro-std uses for its own
    # (gems/urlpattern/docs/contributors/design.md, "Where the library is
    # found").
    dll_folders = Ferro::Std.const_get(:DllFolders)
    dll_folders.for_this_process.add(
      dll_folders.native_folder(
        File.join(File.dirname(File.expand_path(__FILE__)), "urlpattern"), "ferro_urlpattern",
        $LOAD_PATH.resolve_feature_path("ferro/urlpattern/ferro_urlpattern")
      )
    )
  end
end

require "ferro/urlpattern/ferro_urlpattern"
require_relative "urlpattern/internal/identity"
require_relative "urlpattern/internal/arguments"
require_relative "urlpattern/internal/data_members"
require_relative "urlpattern/internal/not_clone"
require_relative "urlpattern/internal/debug_on_regex"
require_relative "urlpattern/error"
require_relative "urlpattern/regex_syntax"
require_relative "urlpattern/quirks/ecma_regexp"
require_relative "urlpattern/regexp"
require_relative "urlpattern/part_type"
require_relative "urlpattern/part_modifier"
require_relative "urlpattern/options"
require_relative "urlpattern/part"
require_relative "urlpattern/url_pattern_options"
require_relative "urlpattern/url_pattern_init"
require_relative "urlpattern/matcher"
require_relative "urlpattern/component"
require_relative "urlpattern/url_pattern_match_input"
require_relative "urlpattern/url_pattern_result"
require_relative "urlpattern/url_pattern"
require_relative "urlpattern/quirks/url_pattern_init"
require_relative "urlpattern/quirks/string_or_init"
require_relative "urlpattern/quirks/match_input"
require_relative "urlpattern/quirks/matcher"
require_relative "urlpattern/quirks/url_pattern_component"
require_relative "urlpattern/quirks/url_pattern"
require_relative "urlpattern/quirks"

module Ferro
  module Urlpattern
    private_constant :Native

    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: MIT
    # SPDX-SnippetCopyrightText: 2018-2021 the Deno authors
    # SPDX-SnippetComment: FULL_WILDCARD_REGEXP_VALUE, parse_pattern_string,
    #   and their documentation from urlpattern 0.6.0 src/parser.rs:11-12,
    #   368-448
    #++

    FULL_WILDCARD_REGEXP_VALUE = -Native.full_wildcard_regexp_value

    def self.parse_pattern_string(input, options, encoding_callback = nil, &block)
      raise TypeError, "wrong argument type #{options.class} (expected #{Options})" unless options.is_a?(Options)

      encode = Arguments.closure("encoding_callback", encoding_callback, block)
      parts = Native.parse_pattern_string(Arguments.text!(input), (_ = options).__send__(:to_native), -> (text) { Arguments.text!(encode.call(text)) })
      parts.map { |part| (_ = Part).__send__(:from_native, part) }
    end

    #--
    # SPDX-SnippetEnd
    #++

    DataMembers.resolve
    private_constant :DataMembers
  end
end
