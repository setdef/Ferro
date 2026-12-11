# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

module Ferro
  module Urlpattern
    module NotClone # :nodoc:
      private def initialize_copy(_source)
        raise TypeError, refusal
      end

      private def marshal_dump
        raise TypeError, refusal
      end

      private def refusal
        "can't copy #{self.class}: urlpattern's #{self.class.name.to_s.split('::').last} is not Clone"
      end
    end

    private_constant :NotClone
  end
end
