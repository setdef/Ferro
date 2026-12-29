# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require "ferro/rfd/ferro_rfd"
require_relative "internal/builder"

module Ferro
  module Rfd
    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: MIT
    # SPDX-SnippetCopyrightText: 2022 Bartłomiej Maryńczak
    # SPDX-SnippetComment: FileDialog and its docs from rfd 0.18.0
    #   src/file_dialog.rs:15-202, and the crate docs in src/lib.rs:38-86
    #++

    class FileDialog
      include Builder

      def initialize
        @consumed_by = nil
        @filters = [] #: Array[native_filter]
        @filters.freeze
        @directory = nil
        @file_name = nil
        @title = nil
        @parent = nil
        @can_create_directories = nil
        @show_hidden_files = nil
        @format_label = nil
      end

      def self.default
        new
      end

      def add_filter(name, extensions)
        live!
        @filters = [*@filters, Rfd.__send__(:filter, name, extensions)].freeze
        self
      end

      def set_directory(path)
        live!
        @directory = Rfd.__send__(:path, path)
        self
      end

      def set_file_name(file_name)
        live!
        @file_name = Rfd.__send__(:string, file_name)
        self
      end

      def set_title(title)
        live!
        @title = Rfd.__send__(:string, title)
        self
      end

      def set_parent(parent)
        live!
        @parent = Rfd.__send__(:parent_pair, parent)
        self
      end

      def set_can_create_directories(can)
        live!
        @can_create_directories = Rfd.__send__(:bool, can)
        self
      end

      def set_show_hidden_files(show)
        live!
        @show_hidden_files = Rfd.__send__(:bool, show)
        self
      end

      def set_format_label(label)
        live!
        @format_label = Rfd.__send__(:string, label)
        self
      end

      def pick_file
        consume("FileDialog#pick_file")
        Native.file_dialog(:pick_file, settings)
      end

      def pick_files
        consume("FileDialog#pick_files")
        Native.file_dialog(:pick_files, settings)
      end

      def pick_folder
        consume("FileDialog#pick_folder")
        Native.file_dialog(:pick_folder, settings)
      end

      def pick_folders
        consume("FileDialog#pick_folders")
        Native.file_dialog(:pick_folders, settings)
      end

      def save_file
        consume("FileDialog#save_file")
        Native.file_dialog(:save_file, settings)
      end

      def debug
        live!
        Native.file_dialog_debug(settings)
      end

      private def settings
        [@filters, @directory, @file_name, @title, @parent, @can_create_directories, @show_hidden_files, @format_label]
      end

      private def keep(settings)
        @filters, directory, @file_name, @title, @parent, @can_create_directories, @show_hidden_files, @format_label = settings
        # A path from Rust may hold a NUL byte, which no Ruby path may.
        @directory = directory && Rfd.__send__(:path, directory)
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
