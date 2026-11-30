# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: Apache-2.0 OR MIT
#++

module Ferro
  module GlobalHotkey
    def self.u32(value) # :nodoc:
      # Required before the classes that build a Modifiers or a HotKey, which
      # check their numbers when the file that defines them is read.
      unless value.is_a?(Integer)
        named = [nil, true, false].include?(value) ? value.inspect : value.class
        raise TypeError, "no implicit conversion of #{named} into Integer"
      end

      Native.u32(value)
    end
    private_class_method :u32
  end
end
