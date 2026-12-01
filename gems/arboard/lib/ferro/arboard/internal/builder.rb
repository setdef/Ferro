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

      private def implicit_string(value)
        String.try_convert(value) || refuse(value, String)
      end

      private def implicit_array(value)
        Array.try_convert(value) || refuse(value, Array)
      end

      private def refuse(value, type)
        given = [nil, true, false].include?(value) ? value.inspect : value.class
        raise TypeError, "no implicit conversion of #{given} into #{type}"
      end

      private def initialize_copy(_source)
        crate_type = self.class.name.split("::").last
        raise TypeError, "can't copy #{self.class}: arboard's #{crate_type} is not Clone"
      end

      private def live!
        raise IOError, "#{self.class} consumed by #{@consumed_by}" if @consumed_by
      end
    end

    private_constant :Builder
  end
end
