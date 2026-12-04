# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: Apache-2.0
#++

require_relative "kdl/version"
require "ferro/kdl/ferro_kdl"
require_relative "kdl/error"
require_relative "kdl/internal/identity"
require_relative "kdl/kdl_diagnostic"
require_relative "kdl/kdl_error"
require_relative "kdl/internal/arguments"
require_relative "kdl/internal/tuple_variant"
require_relative "kdl/kdl_value"
require_relative "kdl/kdl_identifier"
require_relative "kdl/node_key"
require_relative "kdl/internal/snapshot"
require_relative "kdl/internal/loan"
require_relative "kdl/internal/owned"
require_relative "kdl/internal/not_clone"
require_relative "kdl/format_config"
require_relative "kdl/format_config_builder"
require_relative "kdl/kdl_document_format"
require_relative "kdl/kdl_node_format"
require_relative "kdl/kdl_entry_format"
require_relative "kdl/kdl_document"
require_relative "kdl/kdl_node"
require_relative "kdl/kdl_node/entry_iter"
require_relative "kdl/kdl_node/children_iter"
require_relative "kdl/kdl_entry"
require_relative "kdl/de"

module Ferro
  module Kdl
    private_constant :Native, :Arguments
  end
end
