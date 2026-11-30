# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT
#++

require_relative "usage/version"
require "ferro/usage/ferro_usage"

module Ferro
  module Usage
    FEATURES = Native.features.map(&:-@).freeze
  end
end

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
# usage has its help, Markdown, and man page renderers, and the error its
# template engine raises, only with the features that build them
# (doc/contributors/design/gems/usage-lib.md, "Cargo features").
if Ferro::Usage::FEATURES.include?("cli-help")
  require_relative "usage/tera_error"
  require_relative "usage/docs"
end
require_relative "usage/docs/markdown" if Ferro::Usage::FEATURES.include?("markdown")
require_relative "usage/docs/manpage" if Ferro::Usage::FEATURES.include?("manpage")
require_relative "usage/help_template"
require_relative "usage/sh"
require_relative "usage/complete"
require_relative "usage/sdk"
require_relative "usage/go"
require_relative "usage/macros"

module Ferro
  module Usage
    private_constant :Native, :Arguments
  end
end
