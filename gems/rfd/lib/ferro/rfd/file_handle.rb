# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require "ferro/rfd/ferro_rfd"

module Ferro
  module Rfd
    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: MIT
    # SPDX-SnippetCopyrightText: 2022 Bartłomiej Maryńczak
    # SPDX-SnippetComment: FileHandle and its docs from rfd 0.18.0
    #   src/file_handle/mod.rs:1-6, src/file_handle/native.rs:8-121
    #++

    class FileHandle
      private_class_method :new

      def self.from(path)
        new(path)
      end

      def initialize(path) # :nodoc:
        @path = -File.path(path)
        freeze
      end

      def file_name
        Native.file_name(@path)
      end

      def path
        @path
      end

      def inner
        @path
      end

      def read
        Future.__send__(:new, Native.read(@path))
      end

      def write(data)
        string = String.try_convert(data)
        raise TypeError, "no implicit conversion of #{data.nil? ? 'nil' : data.class} into String" unless string

        # The native layer makes the one copy of the bytes, which the Future
        # owns, before this returns.
        Future.__send__(:new, Native.write(@path, string))
      end

      def debug
        Native.file_handle_debug(@path)
      end

      def to_path
        @path
      end

      private def initialize_copy(original)
        super
        freeze
      end

      private def marshal_dump
        @path
      end

      private def marshal_load(path)
        initialize(path)
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
