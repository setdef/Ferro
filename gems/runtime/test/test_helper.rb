# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require "ferro/runtime"
require "minitest/autorun"
require "fileutils"
require "open3"
require "rbconfig"
require "tmpdir"
require "tasks/class_lookups"
require "tasks/data_members"

# Fails each test in which magnus looks up a wrapped type's class, which
# Init_ resolves so that Ractors never race for it.
ClassLookups.watch

# Fails the suite if a Data subclass of the gem had no members resolved
# when the gem loaded (docs/contributors/design/translation.md, "Ractors").
DataMembers.watch("Ferro::Runtime")

# What the runtime tests share: where the gem's files are, the rb-sys
# source its Cargo.lock pins, and a child Ruby that loads the gem.
module RuntimeSuite
  # The gem's directory.
  ROOT = File.expand_path("..", __dir__)

  # The gem's lib directory, for child processes.
  LIB = File.join(ROOT, "lib")

  # The folder the extension and the shared libraries loaded from.
  NATIVE = Ferro::Runtime.const_get(:DllFolders)
    .native_folder(File.join(LIB, "ferro", "runtime"), $LOAD_PATH.resolve_feature_path("ferro/runtime/ferro_runtime"))

  # A child runs outside Bundler: it needs only the gem's lib directory.
  UNBUNDLED = %w[BUNDLE_GEMFILE BUNDLE_BIN_PATH BUNDLER_SETUP BUNDLER_VERSION RUBYOPT RUBYLIB]
    .to_h { |name| [name, nil] }.freeze

  # The shared library that holds magnus and rb-sys, as the build named it
  # for this system.
  def self.core_library
    Dir.children(NATIVE).find { |name| name.match?(/\A(lib)?ferro_runtime_core\.(so|dylib|dll)\z/) } or
      raise "no ferro_runtime_core library in #{NATIVE}; compile the gem first"
  end

  # Rust's standard library, as the build copied it.
  def self.std_library
    Dir.children(NATIVE).find { |name| name.match?(/\A(lib)?std-\h+\.(so|dylib|dll)\z/) } or
      raise "no Rust standard library in #{NATIVE}; compile the gem first"
  end

  # The directory of the rb-sys crate Cargo unpacked to build this gem, at
  # the version its Cargo.lock pins, read offline under Cargo's home, as
  # ferro-url's tests read url's.
  def self.rb_sys_dir
    @rb_sys_dir ||= begin
      version = File.read(File.join(ROOT, "Cargo.lock"))[/^name = "rb-sys"\nversion = "([^"]+)"$/, 1]
      home = ENV.fetch("CARGO_HOME", File.join(Dir.home, ".cargo"))
      found = Dir.glob(File.join("registry", "src", "*", "rb-sys-#{version}"), base: home).first
      (found && File.join(home, found)) || raise("rb-sys #{version} is not unpacked under #{home}; compile the gem first")
    end
  end

  # Runs +script+ in a fresh Ruby that finds the gem in +lib+, with +env+
  # added to its environment, and answers
  # its standard output, standard error, and status. The child reads the
  # script from standard input: Ruby on Windows expands the wildcards and
  # braces of its command line's arguments as a shell would
  # (gems/dirs/test/test_helper.rb says where).
  private def in_child(script, lib: LIB, env: {})
    Open3.capture3(UNBUNDLED.merge(env), RbConfig.ruby, "-I", lib, "-", stdin_data: script)
  end
end
