# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT
#++

require "ferro/rfd/ferro_rfd"
require_relative "file_dialog"
require_relative "async_file_dialog"
require_relative "handles"

# rfd compiles these only for macOS (src/file_dialog.rs:164-178, :341-355),
# an AppKitWindowHandle names a view only there, and the native extension
# reports which platform it was built for.
return unless Ferro::Rfd.const_get(:PLATFORM) == :macos

module Ferro
  module Rfd
    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: MIT
    # SPDX-SnippetCopyrightText: 2022 Bartłomiej Maryńczak
    # SPDX-SnippetComment: the macOS pickers from rfd 0.18.0
    #   src/file_dialog.rs:164-178, 341-355
    #++

    class FileDialog
      def pick_file_or_folder
        consume("FileDialog#pick_file_or_folder")
        Native.file_dialog(:pick_file_or_folder, settings)
      end

      def pick_files_or_folders
        consume("FileDialog#pick_files_or_folders")
        Native.file_dialog(:pick_files_or_folders, settings)
      end
    end

    class AsyncFileDialog
      def pick_file_or_folder
        start(:pick_file_or_folder)
      end

      def pick_files_or_folders
        start(:pick_files_or_folders)
      end
    end

    #--
    # SPDX-SnippetEnd
    #++

    class AppKitWindowHandle
      def debug
        Native.window_handle_debug(Rfd.__send__(:native_window, self))
      end
    end
  end
end
