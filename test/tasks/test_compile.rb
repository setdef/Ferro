# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#++

require "test_helper"
require "json"
require "open3"
require "rbconfig"

# rb_sys's rb_sys:env:default task, shared by every extension task, set
# RB_SYS_CARGO_MANIFEST_DIR once per rake run to the first gem's crate, and
# each Makefile's ?= let that win, so the second gem compiled the first
# gem's crate and shipped a stale extension
# (doc/contributors/design/repository.md, "Builds"). This
# loads the real Rakefile, with every gem's extension task, in a child
# rake and runs the task.
class TestCompile < Minitest::Test
  ROOT = File.expand_path("../..", __dir__)

  CHILD = <<~RUBY
    require "rake"
    Rake.application.init("rake", [])
    Rake.application.load_rakefile
    Rake::Task["rb_sys:env:default"].invoke
    print ENV.fetch("RB_SYS_CARGO_MANIFEST_DIR", "unset"), "|", ENV.fetch("RB_SYS_CARGO_PROFILE", "unset")
  RUBY

  def test_the_shared_env_task_leaves_each_makefile_its_own_crate
    env = { "RB_SYS_CARGO_MANIFEST_DIR" => nil, "RB_SYS_CARGO_PROFILE" => nil }
    output, errors, status = Open3.capture3(env, RbConfig.ruby, "-e", CHILD, chdir: ROOT)

    assert status.success?, errors
    manifest_dir, profile = output.split("|")

    assert_equal "unset", manifest_dir
    assert_equal "release", profile
  end

  SOURCES_CHILD = <<~RUBY
    require "rake"
    require "json"
    Rake.application.init("rake", [])
    Rake.application.load_rakefile
    print JSON.generate(ObjectSpace.each_object(FerroExtensionTask).to_h { |task|
      [task.instance_variable_get(:@ferro_gem).name, task.source_patterns]
    })
  RUBY

  # rb_sys's source_files globs **/Cargo.{toml,lock} and **/.cargo/**/*
  # from the working directory, the repository's root, once per gem as
  # Rake loads the Rakefile. That walks the whole checkout, the shared
  # target/ and the bundle included: on Windows each walk took seconds, a
  # load took up to a minute, and the test watchdog stopped tests that
  # load it.
  def test_each_extension_task_looks_for_its_sources_in_its_own_gem
    output, errors, status = Open3.capture3(RbConfig.ruby, "-e", SOURCES_CHILD, chdir: ROOT)

    assert status.success?, errors
    patterns = JSON.parse(output)

    refute_empty patterns
    patterns.each do |name, globs|
      assert globs.all? { |glob| glob.start_with?("gems/#{name.delete_prefix('ferro-')}/") }, "#{name}: #{globs.inspect}"
    end
  end

  FILES_CHILD = <<~RUBY
    require "rake"
    require "json"
    Rake.application.init("rake", [])
    Rake.application.load_rakefile
    print JSON.generate(ObjectSpace.each_object(FerroExtensionTask).to_h { |task|
      [task.instance_variable_get(:@ferro_gem).dir, FileList[*task.source_patterns].to_a]
    })
  RUBY

  # A source file the patterns miss would leave a stale extension: every
  # tracked file that goes into a gem's compiled extension is among the
  # files of its task, and no file of another gem is.
  def test_each_extension_task_depends_on_every_file_that_goes_into_its_extension
    output, errors, status = Open3.capture3(RbConfig.ruby, "-e", FILES_CHILD, chdir: ROOT)
    assert status.success?, errors
    found = JSON.parse(output)
    listing, = Open3.capture2("git", "ls-files", "gems", chdir: ROOT)
    tracked = listing.lines.map(&:chomp)

    refute_empty found
    found.each do |dir, files|
      compiled = tracked.select do |file|
        (file.start_with?("#{dir}/ext/") && file.match?(/\.(rs|rb|c|h|toml)\z/)) ||
          (file.start_with?("#{dir}/vendor/") && file.match?(%r{\.rs\z|/Cargo\.(toml|lock)\z})) ||
          file.match?(%r{\A#{Regexp.escape(dir)}/Cargo\.(toml|lock)\z})
      end

      refute_empty compiled, dir
      assert_empty compiled - files, dir
      assert(files.all? { |file| file.start_with?("#{dir}/") }, dir)
    end
  end
end
