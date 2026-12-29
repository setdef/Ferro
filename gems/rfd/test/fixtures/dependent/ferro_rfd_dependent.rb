# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

# What a gem that uses ferro-rfd's library does before it loads its
# extension (gems/rfd/docs/contributors/design.md, "A gem that uses
# ferro-rfd"): test/dependent_extension.rb puts this file beside the extension
# it built, with the record of what it built it with.
require "ferro/rfd"
Ferro::Std.const_get(:LibraryFeatures).read("ferro-rfd", __dir__).check!("ferro-rfd_dependent", Ferro::Rfd::FEATURES)
require_relative "dependent"
