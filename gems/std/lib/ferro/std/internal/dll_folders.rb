# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

module Ferro
  module Std
    class DllFolders # :nodoc:
      def self.for_this_process
        installer = Object.const_get(:RubyInstaller)::Runtime if Object.const_defined?(:RubyInstaller)
        new(windows: Gem.win_platform?, ruby_installer: installer, env: ENV)
      end

      def self.native_folder(own, name, resolved, abi: RbConfig::CONFIG["ruby_version"], dlext: RbConfig::CONFIG["DLEXT"])
        # A precompiled gem's loader is a Ruby file in the extension's place,
        # which requires the extension from the folder of the Ruby's ABI
        # beside it (tasks/platform_gem.rb in the repository).
        return File.join(own, abi) if File.file?(File.join(own, "#{name}.rb"))
        return own if File.file?(File.join(own, "#{name}.#{dlext}"))

        _, path = resolved
        File.dirname(path) if path
      end

      def initialize(windows:, ruby_installer:, env:)
        @windows = windows
        @ruby_installer = ruby_installer
        @env = env
        @added = {} #: Hash[String, Object]
        @lock = Mutex.new
      end

      def add(folder)
        return unless @windows && folder

        path = folder.tr("/", "\\")
        @lock.synchronize do
          @added[path] ||= @ruby_installer ? @ruby_installer.add_dll_directory(path) : prepend_to_path(path)
        end
        nil
      end

      private def prepend_to_path(path)
        @env["PATH"] = [path, @env["PATH"]].compact.join(";")
        path
      end
    end
  end
end
