# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Unicode-3.0
#++

# The extension runs on the shared library of std that ferro-std puts in the
# process, and on the ones of rb-sys, bytes, and magnus that ferro-rb_sys,
# ferro-bytes, and ferro-magnus put there.
require "ferro/std"
require "ferro/rb_sys"
require "ferro/bytes"
require "ferro/magnus"
require_relative "litemap/version"
require "ferro/litemap/ferro_litemap"

module Ferro
  module Litemap
    private_constant :Native
  end
end
