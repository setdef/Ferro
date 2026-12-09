# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require "ferro/urlpattern"
require "minitest/autorun"
require "json"
require "open3"
require "tasks/class_lookups"
require "tasks/data_members"

# Fails each test in which magnus looks up a wrapped type's class, which
# Init_ resolves so that Ractors never race for it.
ClassLookups.watch

# Fails the suite if a Data subclass of the gem had no members resolved
# when the gem loaded, so that Ractors never make the first write of them
# (docs/contributors/design/translation.md, "Ractors").
DataMembers.watch("Ferro::Urlpattern")

# What the urlpattern tests share: short names for the gem's classes and
# the patterns they build.
module UrlpatternSuite
  # The gem's directory.
  ROOT = File.expand_path("..", __dir__)

  Pattern = Ferro::Urlpattern::UrlPattern
  Init = Ferro::Urlpattern::UrlPatternInit
  Input = Ferro::Urlpattern::UrlPatternMatchInput
  Options = Ferro::Urlpattern::UrlPatternOptions
  Error = Ferro::Urlpattern::Error

  # An init with only the fields of +fields+ set.
  private def init(**fields)
    Init.default.with(**fields)
  end

  # The pattern for an init with only the fields of +fields+ set.
  private def pattern(options = Options.default, **fields)
    Pattern.parse(init(**fields), options)
  end

  # A match input for a URL's text.
  private def url_input(text)
    Input::Url.new(Ferro::Url::Url.parse(text))
  end

  # A match input for an init with only the fields of +fields+ set.
  private def init_input(**fields)
    Input::Init.new(init(**fields))
  end
end
