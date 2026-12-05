# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT
#++

require_relative "rfd/version"
require "ferro/rfd/ferro_rfd"
require_relative "rfd/error"
require_relative "rfd/internal/data_members"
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
      return string if string.frozen?

      # Ruby 4.0 on Windows, where a C long is 32 bits, raises ArgumentError
      # in String#-@, as in String#freeze, of a String of 2**31 - 1 bytes,
      # its longest, since both resize the buffer. String.new copies the
      # bytes and Kernel#freeze freezes the copy without that resize.
      Kernel.instance_method(:freeze).bind_call(String.new(string, encoding: string.encoding))
    end
    private_class_method :string

    def self.path(value) # :nodoc:
      path = -File.path(value)
      Native.check_path(path)
      path
    end
    private_class_method :path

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

      # Ruby 4.0 on Windows, where a C long is 32 bits, ends the process in
      # String#b of a String of 2**31 - 1 bytes, its longest, and raises
      # ArgumentError in String#freeze of one. String.new with an encoding
      # copies the same bytes to a plain String as String#b does, without
      # the crash, and Kernel#freeze freezes it without the resize that
      # raises.
      Kernel.instance_method(:freeze).bind_call(String.new(string, encoding: Encoding::BINARY))
    end
    private_class_method :bytes

    def self.filter(name, extensions) # :nodoc:
      list = Array.try_convert(extensions)
      raise TypeError, "no implicit conversion of #{extensions.class} into Array" unless list

      name = string(name)
      extensions = list.map { |extension| string(extension.to_s) }.freeze
      [name, extensions]
    end
    private_class_method :filter
  end

  #--
  # SPDX-SnippetEnd
  #++
end

module Ferro
  module Rfd
    DataMembers.resolve
    private_constant :DataMembers
  end
end
