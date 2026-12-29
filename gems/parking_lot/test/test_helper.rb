# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "ferro/parking_lot"
# What ferro-parking_lot loads first where it builds, for the tests that build
# against it on every system.
require "ferro/magnus"
require "ferro/cfg_if"
require "ferro/smallvec"
require "ferro/libc"
require "ferro/windows_link"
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
DataMembers.watch("Ferro::ParkingLot")

# What the parking_lot tests share: where the gem's files are, the folder
# the extension loaded from, and a child Ruby.
module ParkingLotSuite
  # The gem's directory.
  ROOT = File.expand_path("..", __dir__)

  # The gem's lib directory, and those of the gems it loads first, for child
  # processes.
  LIBS = [
    File.join(ROOT, "lib"),
    *%w[ferro/windows_link ferro/libc ferro/smallvec ferro/cfg_if ferro/magnus ferro/bytes ferro/rb_sys ferro/std].map { |feature| File.expand_path("../..", $LOAD_PATH.resolve_feature_path(feature).last) },
  ].freeze

  # Whether this system is one the gem's extension builds on.
  BUILT = RbConfig::CONFIG["host_os"].match?(/linux|mingw|mswin/)

  # The folder the build puts the extension and parking_lot's shared library
  # in.
  NATIVE = File.join(ROOT, "lib", "ferro", "parking_lot")

  # The file name of parking_lot's shared library, as Cargo names a dylib and
  # the build copies it beside the extension.
  DYLIB = "#{'lib' unless Gem.win_platform?}ferro_parking_lot_dylib.#{RbConfig::CONFIG['SOEXT']}"

  # A child runs outside Bundler: it needs only the gems' lib directories.
  UNBUNDLED = %w[BUNDLE_GEMFILE BUNDLE_BIN_PATH BUNDLER_SETUP BUNDLER_VERSION RUBYOPT RUBYLIB]
    .to_h { |name| [name, nil] }.freeze

  # PATH without the extension's folder. On a Windows Ruby without
  # RubyInstaller, loading the gem here put that folder first on PATH, where a
  # child would find the gem's shared library whatever the child loads.
  def self.path_without_native
    native = NATIVE.tr("\\", "/")
    ENV.fetch("PATH", "").split(File::PATH_SEPARATOR).reject { |entry| entry.tr("\\", "/").casecmp?(native) }
      .join(File::PATH_SEPARATOR)
  end

  # Runs +script+ in a fresh Ruby, with +libs+ on its load path and +env+
  # added to its environment, and answers its standard output, standard
  # error, and status. The child reads the script from standard input: Ruby
  # on Windows expands the wildcards and braces of its command line's
  # arguments as a shell would (gems/dirs/test/test_helper.rb says where).
  private def in_child(script, libs: LIBS, env: {})
    includes = libs.flat_map { |lib| ["-I", lib] }
    Open3.capture3(UNBUNDLED.merge(env), RbConfig.ruby, *includes, "-", stdin_data: script)
  end
end

# The toolchain every Ferro gem builds with, as ferro-std holds it.
require File.join(File.dirname(ParkingLotSuite::LIBS.last), "ext", "ferro_std", "toolchain")
