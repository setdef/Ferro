# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT
#++

require_relative "usage/version"
require "ferro/usage/ferro_usage"
require_relative "usage/arguments"
require_relative "usage/error"
require_relative "usage/miette"
require_relative "usage/spec"

# Gems that bind Rust crates to Ruby one to one.
#
# Rust has well-tested crates for jobs Ruby's standard library leaves
# alone, such as reading a command line by a spec. Each Ferro gem binds one
# crate, keeps its names and behavior, and adds nothing of its own.
module Ferro
  # usage specs, through usage-lib 7.4.1.
  #
  # usage (https://usage.jdx.dev) describes a program's command line in
  # KDL: its commands, flags, and arguments, their help, and what they
  # accept. The usage CLI generates a program's reference, man page, and
  # shell completions from that spec, and usage-lib, the library behind it,
  # parses a command line by it. This module binds usage-lib
  # (https://github.com/jdx/usage), which Rust code imports as +usage+, one
  # to one.
  #
  # Read a spec with Spec.from_str or Spec.parse_file. A mistake in a spec
  # raises an Error::UsageErr.
  #
  # === Example
  #
  #   require "ferro/usage"
  #
  #   spec = Ferro::Usage::Spec.from_str(%(bin "mycli"\nflag "-v --verbose"))
  module Usage
    private_constant :Native, :Arguments
  end
end
