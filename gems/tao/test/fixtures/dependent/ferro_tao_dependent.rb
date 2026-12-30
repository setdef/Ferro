# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0
#++

# What a gem that uses ferro-tao's library does before it loads its
# extension (gems/tao/docs/contributors/design.md, "A gem that uses
# ferro-tao"): test/dependent_extension.rb puts this file beside the extension
# it built.
require "ferro/tao"
require_relative "dependent"
