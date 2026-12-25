# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "ferro/stable_deref_trait"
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
DataMembers.watch("Ferro::StableDerefTrait")

# What the stable_deref_trait tests share: where the gem's files are, the
# folder the extension loaded from, what this system's linker records, and
# a child Ruby.
module StableDerefTraitSuite
  # The gem's directory.
  ROOT = File.expand_path("..", __dir__)

  # The gem's lib directory, and those of the gems it loads first, for child
  # processes.
  LIBS = [
    File.join(ROOT, "lib"),
    *%w[ferro/magnus ferro/bytes ferro/rb_sys ferro/std].map { |feature| File.expand_path("../..", $LOAD_PATH.resolve_feature_path(feature).last) },
  ].freeze

  # The extension, as Ruby loaded it, and the folder it loaded from.
  EXTENSION = $LOADED_FEATURES.find { |path| File.basename(path).start_with?("ferro_stable_deref_trait.") }
  NATIVE = File.dirname(EXTENSION)

  # The file name of stable_deref_trait's shared library, as Cargo names a
  # dylib.
  DYLIB = /\A(?:lib)?ferro_stable_deref_trait_dylib\.(?:so|dylib|dll)\z/

  # Whether this system's linker records a library that the linked file
  # imports nothing from, as stable_deref_trait's, which has no code: macOS's
  # does, and Linux's and Windows' don't
  # (gems/stable_deref_trait/docs/contributors/design.md, "What each system
  # loads"). The tests take what each system does from here, so that each
  # runs on all three.
  RECORDS_LIBRARY = RbConfig::CONFIG["host_os"].include?("darwin")

  # A child runs outside Bundler: it needs only the gems' lib directories.
  UNBUNDLED = %w[BUNDLE_GEMFILE BUNDLE_BIN_PATH BUNDLER_SETUP BUNDLER_VERSION RUBYOPT RUBYLIB]
    .to_h { |name| [name, nil] }.freeze

  # The file name of stable_deref_trait's shared library, as the build
  # copied it beside the extension.
  def self.dylib
    Dir.children(NATIVE).find { |name| name.match?(DYLIB) } or
      raise "no shared library of stable_deref_trait in #{NATIVE}; compile the gem first"
  end

  # Runs +script+ in a fresh Ruby, with +libs+ on its load path, and answers
  # its standard output, standard error, and status. The child reads the
  # script from standard input: Ruby on Windows expands the wildcards and
  # braces of its command line's arguments as a shell would
  # (gems/dirs/test/test_helper.rb says where).
  private def in_child(script, libs: LIBS)
    includes = libs.flat_map { |lib| ["-I", lib] }
    Open3.capture3(UNBUNDLED, RbConfig.ruby, *includes, "-", stdin_data: script)
  end
end

# The toolchain every Ferro gem builds with, as ferro-std holds it.
require File.join(File.dirname(StableDerefTraitSuite::LIBS.last), "ext", "ferro_std", "toolchain")
