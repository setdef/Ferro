# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

module Ferro
  module Arboard
    module Builder # :nodoc:
      private def consume(name)
        live!
        @consumed_by = name
      end

      private def live!
        raise IOError, "#{self.class} consumed by #{@consumed_by}" if @consumed_by
      end
    end

    private_constant :Builder
  end
end
