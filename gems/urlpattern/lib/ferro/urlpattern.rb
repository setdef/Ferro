# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require "ferro/url"
require_relative "urlpattern/version"
require "ferro/urlpattern/ferro_urlpattern"
require_relative "urlpattern/internal/identity"
require_relative "urlpattern/internal/arguments"
require_relative "urlpattern/internal/data_members"
require_relative "urlpattern/error"
require_relative "urlpattern/regex_syntax"
require_relative "urlpattern/quirks/ecma_regexp"
require_relative "urlpattern/url_pattern_options"
require_relative "urlpattern/url_pattern_init"
require_relative "urlpattern/matcher"
require_relative "urlpattern/component"
require_relative "urlpattern/url_pattern_match_input"
require_relative "urlpattern/url_pattern_result"
require_relative "urlpattern/url_pattern"

module Ferro
  module Urlpattern
    private_constant :Native

    DataMembers.resolve
    private_constant :DataMembers
  end
end
