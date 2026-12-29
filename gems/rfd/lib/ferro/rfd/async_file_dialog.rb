# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require "ferro/rfd/ferro_rfd"
require_relative "internal/builder"
require_relative "file_dialog"
require_relative "future"

module Ferro
  module Rfd
    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: MIT
    # SPDX-SnippetCopyrightText: 2022 Bartłomiej Maryńczak
    # SPDX-SnippetComment: AsyncFileDialog and its docs from rfd 0.18.0
    #   src/file_dialog.rs:203-383, src/lib.rs:79-86, examples/async.rs
    #++

    class AsyncFileDialog
      include Builder

      def initialize
        @consumed_by = nil
        @file_dialog = FileDialog.new
      end

      def self.default
        new
      end

      def add_filter(name, extensions)
        live!
        @file_dialog = @file_dialog.dup.add_filter(name, extensions)
        self
      end

      def set_directory(path)
        live!
        @file_dialog = @file_dialog.dup.set_directory(path)
        self
      end

      def set_file_name(file_name)
        live!
        @file_dialog = @file_dialog.dup.set_file_name(file_name)
        self
      end

      def set_title(title)
        live!
        @file_dialog = @file_dialog.dup.set_title(title)
        self
      end

      def set_parent(parent)
        live!
        @file_dialog = @file_dialog.dup.set_parent(parent)
        self
      end

      def set_can_create_directories(can)
        live!
        @file_dialog = @file_dialog.dup.set_can_create_directories(can)
        self
      end

      def set_show_hidden_files(show)
        live!
        @file_dialog = @file_dialog.dup.set_show_hidden_files(show)
        self
      end

      def set_format_label(label)
        live!
        @file_dialog = @file_dialog.dup.set_format_label(label)
        self
      end

      def pick_file
        start(:pick_file)
      end

      def pick_files
        start(:pick_files)
      end

      def pick_folder
        start(:pick_folder)
      end

      def pick_folders
        start(:pick_folders)
      end

      def save_file
        start(:save_file)
      end

      def debug
        live!
        Native.async_file_dialog_debug(settings)
      end

      private def start(call)
        consume("AsyncFileDialog##{call}")
        Future.__send__(:new, Native.async_file_dialog(call, settings))
      end

      private def settings
        @file_dialog.__send__(:settings)
      end

      private def keep(settings)
        @file_dialog.__send__(:keep, settings)
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
