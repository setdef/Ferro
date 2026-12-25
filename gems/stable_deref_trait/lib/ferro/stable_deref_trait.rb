# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

# The extension and stable_deref_trait's shared library run on the shared
# library of std that ferro-std puts in the process, and the extension on
# the ones of rb-sys, bytes, and magnus that ferro-rb_sys, ferro-bytes, and
# ferro-magnus put there.
require "ferro/std"
require "ferro/rb_sys"
require "ferro/bytes"
require "ferro/magnus"
require_relative "stable_deref_trait/version"
require "ferro/stable_deref_trait/ferro_stable_deref_trait"

module Ferro
  module StableDerefTrait
    private_constant :Native
  end
end
