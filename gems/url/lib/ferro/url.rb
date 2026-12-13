# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require_relative "url/version"
require "ferro/runtime"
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
require_relative "url/form_urlencoded"

module Ferro
  #--
  # SPDX-SnippetBegin
  # SPDX-License-Identifier: MIT OR Apache-2.0
  # SPDX-SnippetCopyrightText: 2013-2025 The rust-url developers
  # SPDX-SnippetComment: the crate overview from url 2.5.9 src/lib.rs:9-128
  #++

  module Url
    private_constant :Native, :Arguments
  end

  #--
  # SPDX-SnippetEnd
  #++
end
