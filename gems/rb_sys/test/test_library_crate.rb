# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"
require File.join(RbSysSuite::ROOT, "ext", "ferro_rb_sys", "library_crate")

# A gem that uses rb-sys's shared library compiles against a copy of the
# library's crate, which its extconf.rb writes with
# FerroRbSysLibraryCrate.
class TestLibraryCrate < Minitest::Test
  include RbSysSuite

  SOURCE = File.join(ROOT, "ext", "ferro_rb_sys_dylib")

  private def files(folder)
    Dir.glob("**/*", base: folder).select { |file| File.file?(File.join(folder, file)) }.sort
      .to_h { |file| [file, File.binread(File.join(folder, file))] }
  end

  private def in_gem
    Dir.mktmpdir("ferro-rb_sys-library-crate") do |dir|
      yield dir, File.join(dir, FerroRbSysLibraryCrate::FOLDER)
    end
  end

  def test_it_writes_the_crate_into_the_gem_with_its_files_times
    in_gem do |gem, folder|
      assert FerroRbSysLibraryCrate.new.write(gem)
      assert_equal files(SOURCE), files(folder)
      assert_equal File.mtime(File.join(SOURCE, "Cargo.toml")), File.mtime(File.join(folder, "Cargo.toml"))
    end
  end

  # A file written again would have Cargo compile the crate again.
  def test_it_leaves_a_crate_the_gem_holds_alone
    in_gem do |gem, folder|
      FerroRbSysLibraryCrate.new.write(gem)
      File.utime(Time.at(0), Time.at(0), File.join(folder, "Cargo.toml"))

      refute FerroRbSysLibraryCrate.new.write(gem)
      assert_equal Time.at(0), File.mtime(File.join(folder, "Cargo.toml"))
    end
  end

  # As a gem that uses bytes's shared library takes ferro-bytes's crate.
  def test_it_writes_another_crate_into_the_folder_it_is_given
    in_gem do |gem, _|
      Dir.mktmpdir("ferro-rb_sys-other-crate") do |source|
        File.write(File.join(source, "Cargo.toml"), "[package]\n")

        assert FerroRbSysLibraryCrate.new(source:, folder: "vendor/other_dylib").write(gem)
        assert_equal files(source), files(File.join(gem, "vendor", "other_dylib"))
        refute_path_exists File.join(gem, FerroRbSysLibraryCrate::FOLDER)
      end
    end
  end

  # As after a release of ferro-rb_sys that changed or removed a file.
  def test_it_replaces_a_crate_that_differs
    in_gem do |gem, folder|
      FerroRbSysLibraryCrate.new.write(gem)
      File.write(File.join(folder, "Cargo.toml"), "")
      File.write(File.join(folder, "stale.rs"), "")

      assert FerroRbSysLibraryCrate.new.write(gem)
      assert_equal files(SOURCE), files(folder)
    end
  end
end
