# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#++

require "test_helper"
require "fileutils"
require "tmpdir"

# Tracked answers from what git lists, so an ignored folder in the working
# tree, such as the build output a workspace keeps between runs, never
# changes the repository's gems.
class TestTracked < Minitest::Test
  def setup
    @root = Dir.mktmpdir("ferro-tracked")
    system("git", "init", "-q", @root, exception: true)
    write("gems/kept/kept.gemspec")
    write("gems/kept/test/test_kept.rb")
    write("gems/kept/test/desktop/test_desk.rb")
    write(".gitignore", "*.so\n")
    system("git", "-C", @root, "add", ".", exception: true)
    write("gems/leftover/lib/ferro/leftover/ferro_leftover.so")
    write("gems/kept/test/test_untracked.rb")
  end

  def teardown
    FileUtils.remove_entry(@root)
  end

  private def write(path, text = "")
    full = File.join(@root, path)
    FileUtils.mkdir_p(File.dirname(full))
    File.write(full, text)
  end

  def test_gem_dirs_leave_out_a_folder_git_does_not_list
    assert_equal ["gems/kept"], Tracked.gem_dirs(@root)
    assert_includes Dir.children(File.join(@root, "gems")), "leftover"
  end

  def test_files_leave_out_a_file_git_does_not_list
    assert_equal %w[gems/kept/test/desktop/test_desk.rb gems/kept/test/test_kept.rb],
      Tracked.files(@root, "gems/kept/test/**/test_*.rb")
  end

  def test_a_star_stops_at_a_slash
    assert_equal ["gems/kept/test/test_kept.rb"], Tracked.files(@root, "gems/*/test/test_*.rb")
  end

  def test_files_fail_where_git_does
    assert_raises(RuntimeError) { Tracked.files(@root, "../outside") }
  end
end
