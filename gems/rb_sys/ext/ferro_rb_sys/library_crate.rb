# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "fileutils"

# Writes the crate of a Ferro gem's shared library, by default rb-sys's,
# ferro_rb_sys_dylib, into a gem whose Rust uses the library. Cargo
# compiles such a gem against the crate's source, and its Cargo.toml needs
# a path that holds both in a checkout of the repository and in an
# installed gem, where the other gem's folder has its version in its name
# (gems/rb_sys/docs/contributors/design.md, "A gem that uses
# ferro-rb_sys"). Every Ferro gem whose Rust uses another's shared library
# uses rb-sys's too, and so requires ferro-rb_sys, so this class copies the
# crates of the other gems' libraries as well. Released gems call it, so what
# it answers changes only in a breaking release of ferro-rb_sys.
class FerroRbSysLibraryCrate
  # Where rb-sys's crate goes in a gem: the path the gem's Cargo.toml gives,
  # in a folder git ignores.
  FOLDER = "ext/ferro_rb_sys_dylib"

  # [source] The crate to copy: by default rb-sys's, of the ferro-rb_sys
  #   this file is in.
  # [folder] Where the crate goes in a gem, relative to the gem: by default
  #   FOLDER.
  def initialize(source: File.expand_path("../ferro_rb_sys_dylib", __dir__), folder: FOLDER)
    @source = source
    @folder = folder
  end

  # Writes the crate into the gem in +gem_dir+ unless the gem holds it
  # already, and answers whether it wrote it. A file keeps its time, so
  # Cargo sees no change where there is none.
  def write(gem_dir)
    folder = File.join(gem_dir, @folder)
    return false if contents(folder) == contents(@source)

    FileUtils.rm_rf(folder)
    FileUtils.mkdir_p(File.dirname(folder))
    FileUtils.cp_r(@source, folder, preserve: true)
    true
  end

  private def contents(folder)
    Dir.glob("**/*", base: folder).sort.filter_map do |file|
      path = File.join(folder, file)
      [file, File.binread(path)] if File.file?(path)
    end
  end
end
