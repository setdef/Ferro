# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

# What a gem that uses ferro-arboard's library does before it loads its
# extension (gems/arboard/docs/contributors/design.md, "A gem that uses
# ferro-arboard"): test/dependent_extension.rb puts this file beside the extension
# it built, with the record of what it built it with.
require "ferro/arboard"
Ferro::Std.const_get(:LibraryFeatures).read("ferro-arboard", __dir__).check!("ferro-arboard_dependent", Ferro::Arboard::FEATURES)
require_relative "dependent"
