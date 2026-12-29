# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

# What a gem that uses ferro-usage_lib's library does before it loads its
# extension (gems/usage_lib/docs/contributors/design.md, "A gem that uses
# ferro-usage_lib"): test/test_sharing.rb puts this file beside the extension it
# built, with the record of what it built it with.
require "ferro/usage_lib"
Ferro::Std.const_get(:LibraryFeatures).read("ferro-usage_lib", __dir__).check!("ferro-usage_lib_dependent", Ferro::UsageLib::FEATURES)
require_relative "dependent"
