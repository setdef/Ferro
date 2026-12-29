# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0 OR Zlib
#++

module Ferro
  module RawWindowHandle
    module Holder # :nodoc:
      private def held
        @held
      end

      private def hold(value)
        @held = value
        freeze
      end

      private def marshal_dump
        held
      end

      private def marshal_load(value)
        hold(value)
      end
    end

    private_constant :Holder
  end
end
