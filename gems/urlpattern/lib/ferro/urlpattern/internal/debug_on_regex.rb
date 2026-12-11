# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

module Ferro
  module Urlpattern
    module DebugOnRegex # :nodoc:
      def respond_to?(name, include_all = false)
        (name.to_s == "debug") ? regex? : super
      end

      private def debug_when_regex
        return yield if regex?

        # Calling `method_missing` here would word the error by whichever
        # call failed last, and sometimes say `private method`. Ruby takes
        # the name as a Symbol, which Steep's signature for it does not allow.
        raise NoMethodError.new("undefined method 'debug' for an instance of #{self.class}", (_ = :debug), [], receiver: self)
      end

      private def regex?
        (_ = self).__send__(:regexps).compact.all?(String)
      end
    end

    private_constant :DebugOnRegex
  end
end
