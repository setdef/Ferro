# frozen_string_literal: true

require "test_helper"
require "open3"
require "rbconfig"
require "tmpdir"
require_relative "../../tasks/ferro_gems"

# Tests what a gem's extconf.rb has rb_sys's Makefile hand rb-sys's build
# script: every RbConfig entry as RBCONFIG_<key>, except on Windows, where
# keys that differ only in case would arrive as one variable, so bindgen
# lost CPPFLAGS and with it -DSIZEOF_RB_LEN_T=8
# (docs/contributors/design/repository.md, "Builds"). Each test writes the
# gem's real Makefile with its real extconf.rb, on every system, with
# Gem.win_platform? answering as on the system the test is about, and on
# Windows with RbConfig's host_os as there too, since a gem that only
# Windows's Ferro gems use builds nothing for another host_os.
class TestRbconfigEnv < Minitest::Test
  ROOT = File.expand_path("../..", __dir__)

  # The RBCONFIG_ variables the Makefile exports, as extconf.rb writes it
  # on Windows if +windows+, and elsewhere otherwise.
  private def exported(gem, windows:)
    extconf = Dir.glob(File.join(ROOT, "gems", gem, "ext", "*", "extconf.rb")).fetch(0)
    Dir.mktmpdir("ferro-rbconfig-env") do |dir|
      host = %(RbConfig::CONFIG["host_os"] = "mingw32"; ) if windows
      script = "def Gem.win_platform? = #{windows}; #{host}load ARGV.fetch(0)"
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

  # The gems whose build runs rb-sys's build script: every gem but
  # ferro-std, whose extension declares the few functions of Ruby's C API
  # it calls itself (gems/std/docs/contributors/design.md, "How the
  # extension reaches Ruby").
  RB_SYS_GEMS = FERRO_GEMS.select do |gem|
    File.read(File.join(ROOT, gem.dir, "Cargo.lock")).include?(%(name = "rb-sys"\n))
  end

  def test_every_gem_but_ferro_std_builds_rb_sys
    assert_equal FERRO_GEMS.map(&:name) - ["ferro-std"], RB_SYS_GEMS.map(&:name)
  end

  # Each gem is a test of its own, since each writes a Makefile with mkmf,
  # which takes seconds on Windows. One that builds on some systems alone is
  # tested for those (FerroGem#built_on?).
  RB_SYS_GEMS.select { |gem| gem.built_on?("windows") }.map(&:short_name).each do |gem|
    name = gem.tr("-", "_")
    define_method("test_on_windows_no_two_keys_#{name}_exports_differ_only_in_case") do
      names = exported(gem, windows: true)

      assert_includes names, "RBCONFIG_host_os"
      assert_empty names.group_by(&:downcase).values.select { |keys| keys.size > 1 }
      assert_empty names & ambiguous.map { |key| "RBCONFIG_#{key}" }
    end
  end

  RB_SYS_GEMS.select(&:built_on?).map(&:short_name).each do |gem|
    define_method("test_elsewhere_#{gem.tr('-', '_')}_exports_every_key") do
      assert_empty RbConfig::CONFIG.keys.map { |key| "RBCONFIG_#{key}" } - exported(gem, windows: false)
    end
  end
end
