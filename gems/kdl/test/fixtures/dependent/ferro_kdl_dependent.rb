# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0
#++

# What a gem that uses ferro-kdl's library does before it loads its
# extension (gems/kdl/docs/contributors/design.md, "A gem that uses
# ferro-kdl"): test/test_sharing.rb puts this file beside the extension it
# built, with the record of what it built it with.
require "ferro/kdl"
Ferro::Std.const_get(:LibraryFeatures).read("ferro-kdl", __dir__).check!("ferro-kdl_dependent", Ferro::Kdl::FEATURES)
require_relative "dependent"
