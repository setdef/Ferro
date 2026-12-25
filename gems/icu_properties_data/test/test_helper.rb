# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Unicode-3.0
#++

require "ferro/icu_properties_data"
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
DataMembers.watch("Ferro::IcuPropertiesData")

# What the icu_properties_data tests share: where the gem's files are, the
# folder the extension loaded from, and a child Ruby.
module IcuPropertiesDataSuite
  # The gem's directory.
  ROOT = File.expand_path("..", __dir__)

  # The gem's lib directory, and those of the gems it loads first, for child
  # processes.
  LIBS = [
    File.join(ROOT, "lib"),
    *%w[ferro/magnus ferro/bytes ferro/rb_sys ferro/std].map { |feature| File.expand_path("../..", $LOAD_PATH.resolve_feature_path(feature).last) },
  ].freeze

  # The folder the extension loaded from, where the gem carries
  # icu_properties_data's shared library.
  NATIVE = Ferro::Std.const_get(:DllFolders)
    .native_folder(File.join(ROOT, "lib", "ferro", "icu_properties_data"), "ferro_icu_properties_data",
      $LOAD_PATH.resolve_feature_path("ferro/icu_properties_data/ferro_icu_properties_data"))

  # The file name of icu_properties_data's shared library, as Cargo names a
  # dylib.
  DYLIB = /\A(?:lib)?ferro_icu_properties_data_dylib\.(?:so|dylib|dll)\z/

  # Whether the linker records a library that a library imports nothing from,
  # so that the loader asks for it: ld64 on macOS does, and the GNU linkers,
  # with rustc's --as-needed, and Windows' PE imports don't
  # (gems/icu_properties_data/docs/contributors/design.md, "Where the library
  # is found"). Each test of what loads expects what its system does.
  RECORDS_UNUSED_LIBRARY = RbConfig::CONFIG["host_os"].include?("darwin")

  # A child runs outside Bundler: it needs only the gems' lib directories.
  UNBUNDLED = %w[BUNDLE_GEMFILE BUNDLE_BIN_PATH BUNDLER_SETUP BUNDLER_VERSION RUBYOPT RUBYLIB]
    .to_h { |name| [name, nil] }.freeze

  # The file name of icu_properties_data's shared library, as the build
  # copied it beside the extension.
  def self.dylib
    Dir.children(NATIVE).find { |name| name.match?(DYLIB) } or
      raise "no shared library of icu_properties_data in #{NATIVE}; compile the gem first"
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
require File.join(File.dirname(IcuPropertiesDataSuite::LIBS.last), "ext", "ferro_std", "toolchain")
