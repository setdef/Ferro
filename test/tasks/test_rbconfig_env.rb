# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#++

require "test_helper"
require "open3"
require "rbconfig"
require "tmpdir"

# Tests what a gem's extconf.rb has rb_sys's Makefile hand rb-sys's build
# script: every RbConfig entry as RBCONFIG_<key>, except on Windows, where
# keys that differ only in case would arrive as one variable, so bindgen
# lost CPPFLAGS and with it -DSIZEOF_RB_LEN_T=8
# (docs/contributors/design/repository.md, "Builds"). Each test writes the
# gem's real Makefile with its real extconf.rb, on every system, with
# Gem.win_platform? answering as on the system the test is about.
class TestRbconfigEnv < Minitest::Test
  ROOT = File.expand_path("../..", __dir__)

  # The gems whose extconf.rb leaves those keys out: every gem.
  GEMS = %w[arboard global_hotkey idna notify_rust rfd time url usage_lib].freeze

  # The RBCONFIG_ variables the Makefile exports, as extconf.rb writes it
  # on Windows if +windows+, and elsewhere otherwise.
  private def exported(gem, windows:)
    extconf = Dir.glob(File.join(ROOT, "gems", gem, "ext", "*", "extconf.rb")).fetch(0)
    Dir.mktmpdir("ferro-rbconfig-env") do |dir|
      script = "def Gem.win_platform? = #{windows}; load ARGV.fetch(0)"
      output, status = Open3.capture2e(RbConfig.ruby, "-e", script, extconf, chdir: dir)
      assert status.success?, output
      File.read(File.join(dir, "Makefile")).scan(/^export (RBCONFIG_\S+) :=/).flatten
    end
  end

  private def ambiguous
    RbConfig::CONFIG.keys.group_by(&:downcase).values.select { |keys| keys.size > 1 }.flatten
  end

  def test_some_keys_differ_only_in_case
    refute_empty ambiguous, "RbConfig has no keys that differ only in case, so these tests check nothing"
  end

  # Each gem is a test of its own, since each writes a Makefile with mkmf,
  # which takes seconds on Windows.
  GEMS.each do |gem|
    name = gem.tr("-", "_")
    define_method("test_on_windows_no_two_keys_#{name}_exports_differ_only_in_case") do
      names = exported(gem, windows: true)

      assert_includes names, "RBCONFIG_host_os"
      assert_empty names.group_by(&:downcase).values.select { |keys| keys.size > 1 }
      assert_empty names & ambiguous.map { |key| "RBCONFIG_#{key}" }
    end

    define_method("test_elsewhere_#{name}_exports_every_key") do
      assert_empty RbConfig::CONFIG.keys.map { |key| "RBCONFIG_#{key}" } - exported(gem, windows: false)
    end
  end
end
