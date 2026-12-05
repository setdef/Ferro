# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#++

require "test_helper"
require "fileutils"
require "open3"
require "rbconfig"
require "tmpdir"

# Tests where a gem's extconf.rb has Cargo build on Windows. gcc-ar
# refuses a path past 260 characters, and rb-sys's build script archives C
# code under the target folder, so a deep gem folder (Bundler's, for a git
# source) failed to compile (setdef/Ferro #300). When ./target is deep and
# the installer set no RB_SYS_CARGO_TARGET_DIR, extconf.rb builds in a
# short folder of the temporary folder instead
# (docs/contributors/design/repository.md, "Builds"). Each test writes the
# gem's real Makefile with its real extconf.rb, on every system, with
# Gem.win_platform? answering true where it would not.
class TestShortTarget < Minitest::Test
  ROOT = File.expand_path("../..", __dir__)

  GEMS = %w[arboard global_hotkey idna kdl notify_rust rfd time url usage_lib].freeze

  # Runs extconf.rb as on Windows, in a folder +depth+ levels of 40
  # characters deep, with +env+ added to the environment and a temporary
  # folder named +temporary+ inside the test's own, and answers the
  # Makefile's text and the folder that holds the temporary folder.
  private def makefile(gem, depth:, env: {}, temporary: "")
    extconf = Dir.glob(File.join(ROOT, "gems", gem, "ext", "*", "extconf.rb")).fetch(0)
    Dir.mktmpdir("s") do |tmp|
      work = File.join(tmp, Array.new(depth) { "d" * 40 })
      FileUtils.mkdir_p(work)
      temporary = temporary.empty? ? tmp : File.join(tmp, temporary)
      FileUtils.mkdir_p(temporary)
      script = "def Gem.win_platform? = true; load ARGV.fetch(0)"
      output, status = Open3.capture2e({ "RB_SYS_CARGO_TARGET_DIR" => nil, "TMPDIR" => temporary, "TMP" => temporary, "TEMP" => temporary }.merge(env),
        RbConfig.ruby, "-e", script, extconf, chdir: work)
      assert status.success?, output
      [File.read(File.join(work, "Makefile")), temporary]
    end
  end

  GEMS.each do |gem|
    name = gem.tr("-", "_")

    define_method("test_#{name}_builds_in_a_short_folder_when_its_own_is_deep") do
      text, temporary = makefile(gem, depth: 3)

      line = text[/^export RB_SYS_CARGO_TARGET_DIR := (\S+)$/, 1]
      refute_nil line, "a deep folder leaves Cargo's target where it is"
      assert_equal temporary, File.dirname(line)
      assert_operator line.size, :<=, 100
      assert_match(/^RUBYGEMS_CLEAN_DIRS = .* #{Regexp.escape(line)}$/, text)
    end
  end

  def test_a_shallow_folder_keeps_cargos_target
    text, = makefile("idna", depth: 0)

    refute_match(/^export RB_SYS_CARGO_TARGET_DIR/, text)
  end

  def test_a_target_folder_the_installer_chose_stays
    text, = makefile("idna", depth: 3, env: { "RB_SYS_CARGO_TARGET_DIR" => "chosen" })

    refute_match(/^export RB_SYS_CARGO_TARGET_DIR/, text)
  end

  def test_a_temporary_folder_the_makefile_would_split_is_not_used
    ["a b", "a(b)", "a$b"].each do |name|
      text, = makefile("idna", depth: 3, temporary: name)

      refute_match(/^export RB_SYS_CARGO_TARGET_DIR/, text, name)
    end
  end

  def test_a_temporary_folder_too_deep_to_help_is_not_used
    text, = makefile("idna", depth: 3, temporary: File.join(Array.new(3) { "t" * 40 }))

    refute_match(/^export RB_SYS_CARGO_TARGET_DIR/, text)
  end

  def test_each_build_folder_has_a_short_folder_of_its_own
    folders = [3, 4].map { |depth| makefile("idna", depth:).first[/^export RB_SYS_CARGO_TARGET_DIR := (\S+)$/, 1] }

    assert_equal 2, folders.map { |folder| File.basename(folder) }.uniq.size
  end

  def test_elsewhere_the_folder_is_not_touched
    skip "On Windows the folder is used" if Gem.win_platform?

    extconf = Dir.glob(File.join(ROOT, "gems", "idna", "ext", "*", "extconf.rb")).fetch(0)
    Dir.mktmpdir("s") do |tmp|
      work = File.join(tmp, Array.new(3) { "d" * 40 })
      FileUtils.mkdir_p(work)
      output, status = Open3.capture2e({ "RB_SYS_CARGO_TARGET_DIR" => nil }, RbConfig.ruby, extconf, chdir: work)

      assert status.success?, output
      refute_match(/^export RB_SYS_CARGO_TARGET_DIR/, File.read(File.join(work, "Makefile")))
    end
  end
end
