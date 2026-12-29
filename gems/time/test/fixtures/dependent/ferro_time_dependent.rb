# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

# What a gem that uses ferro-time's library does before it loads its
# extension (gems/time/docs/contributors/design.md, "A gem that uses
# ferro-time"): test/test_sharing.rb puts this file beside the extension it
# built, with the record of what it built it with.
require "ferro/time"
Ferro::Std.const_get(:LibraryFeatures).read("ferro-time", __dir__).check!("ferro-time_dependent", Ferro::Time::FEATURES)
require_relative "dependent"
