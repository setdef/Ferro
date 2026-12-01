# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#++

require "test_helper"

# Each gem ships copies of the license texts its files use, since a gem
# cannot package files outside its own directory. REUSE checks the root
# copies, so the gem's must match them.
class TestLicenses < Minitest::Test
  ROOT = File.expand_path("..", __dir__)

  def test_each_gems_license_texts_match_the_roots
    copies = Tracked.files(ROOT, "gems/*/LICENSES/*.txt")

    refute_empty copies
    copies.each do |copy|
      original = File.join(ROOT, "LICENSES", File.basename(copy))

      assert File.exist?(original), "#{copy} has no counterpart in LICENSES/"
      assert_equal File.read(original), File.read(File.join(ROOT, copy)), "#{copy} differs from LICENSES/"
    end
  end

  def test_each_gem_ships_the_licenses_its_identifiers_name
    refute_empty Tracked.gem_dirs(ROOT)
    Tracked.gem_dirs(ROOT).each do |gem|
      # Each Cargo.lock is CC0-1.0, through its .license file.
      sources = Tracked.files(
        ROOT,
        *%w[lib sig ext].product(%w[rb rbs rs toml]).map { |dir, extension| "#{gem}/#{dir}/**/*.#{extension}" },
        *%w[rdoc md toml].map { |extension| "#{gem}/*.#{extension}" }
      )
      # REUSE-IgnoreStart
      used = sources
        .flat_map { |path| File.read(File.join(ROOT, path)).scan(/SPDX-License-Identifier: (.+)$/).flatten }
        .flat_map { |expression| expression.split(/\s+(?:OR|AND)\s+/) }.uniq
      # REUSE-IgnoreEnd
      shipped = Tracked.files(ROOT, "#{gem}/LICENSES/*.txt").map { |path| File.basename(path, ".txt") }

      assert_empty used + ["CC0-1.0"] - shipped, "#{gem} uses licenses it does not ship"
    end
  end
end
