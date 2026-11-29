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
require_relative "usage/model"
require_relative "usage/spec"
require_relative "usage/spec/admonition"
require_relative "usage/spec/arg"
require_relative "usage/spec/flag"
require_relative "usage/spec/choices"
require_relative "usage/spec/clause"
require_relative "usage/spec/complete"
require_relative "usage/spec/effect"
require_relative "usage/spec/exit_code"
require_relative "usage/spec/group"
require_relative "usage/spec/mount"
require_relative "usage/spec/output"
require_relative "usage/spec/unknown_env"
require_relative "usage/spec/unknown_flags"
require_relative "usage/spec/view"
require_relative "usage/spec/flagset"
require_relative "usage/spec/data_types"
require_relative "usage/spec/config_type"
require_relative "usage/spec/config"
require_relative "usage/spec/cmd"
require_relative "usage/spec/builder"
require_relative "usage/warn"
require_relative "usage/parse"
require_relative "usage/docs"
require_relative "usage/docs/markdown"
require_relative "usage/docs/manpage"
require_relative "usage/help_template"
require_relative "usage/sh"
require_relative "usage/complete"
require_relative "usage/sdk"
require_relative "usage/go"
require_relative "usage/macros"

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
    # The Cargo features of usage-lib this gem's extension was built
    # with, a frozen Array of their names: +validation+, which evaluates
    # an argument's <tt>validate=</tt> expression, and
    # +unstable_choices_env+, which reads choices from the environment.
    # An installer chooses them, as Cargo's own <tt>--features</tt>:
    # <tt>gem install ferro-usage-lib -- --features=validation</tt>. An
    # item only a feature compiles is defined only in a build with it.
    #
    # === Example
    #
    #   Ferro::Usage::FEATURES.include?("validation") # => false, by default
    FEATURES = Native.features.map(&:-@).freeze

    private_constant :Native, :Arguments
  end
end
