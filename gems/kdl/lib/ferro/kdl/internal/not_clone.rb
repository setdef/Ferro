# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: Apache-2.0
#++

module Ferro
  module Kdl
    module NotClone # :nodoc:
      def freeze
        @native.freeze
        super
      end
    end

    private_constant :NotClone
  end
end
