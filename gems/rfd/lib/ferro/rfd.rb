# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT
#++

require_relative "rfd/version"
require "ferro/rfd/ferro_rfd"
require_relative "rfd/error"
require_relative "rfd/handles"
require_relative "rfd/message_level"
require_relative "rfd/message_buttons"
require_relative "rfd/message_dialog_result"
require_relative "rfd/file_handle"
require_relative "rfd/future"
require_relative "rfd/file_dialog"
require_relative "rfd/async_file_dialog"
require_relative "rfd/message_dialog"
require_relative "rfd/async_message_dialog"
require_relative "rfd/apple"

module Ferro
  #--
  # SPDX-SnippetBegin
  # SPDX-License-Identifier: MIT
  # SPDX-SnippetCopyrightText: 2022 Bartłomiej Maryńczak
  # SPDX-SnippetComment: the crate overview from rfd 0.18.0 src/lib.rs:1-86
  #++

  module Rfd
    private_constant :PLATFORM, :Native

    FEATURES = Native.features.map(&:-@).freeze

    def self.string(value) # :nodoc:
      string = String.try_convert(value)
      raise TypeError, "no implicit conversion of #{value.nil? ? 'nil' : value.class} into String" unless string

      Native.check_string(string)
      -string
    end
    private_class_method :string

    def self.path(value) # :nodoc:
      path = -File.path(value)
      Native.check_path(path)
      path
    end
    private_class_method :path

    def self.text(value) # :nodoc:
      text = string(value)
      Native.check_text(text)
      text
    end
    private_class_method :text

    def self.bool(value) # :nodoc:
      return true if true.equal?(value)
      return false if false.equal?(value)

      named = value.nil? ? "nil" : value.class
      raise TypeError, "no implicit conversion of #{named} into true or false"
    end
    private_class_method :bool

    def self.bytes(value) # :nodoc:
      string = String.try_convert(value)
      raise TypeError, "no implicit conversion of #{value.nil? ? 'nil' : value.class} into String" unless string

      string.b.freeze
    end
    private_class_method :bytes

    def self.filter(name, extensions) # :nodoc:
      list = Array.try_convert(extensions)
      raise TypeError, "no implicit conversion of #{extensions.class} into Array" unless list

      name = string(name)
      extensions = list.map { |extension| -extension.to_s }.freeze
      Native.check_filter(name, extensions)
      [name, extensions]
    end
    private_class_method :filter
  end

  #--
  # SPDX-SnippetEnd
  #++
end
