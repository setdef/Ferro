# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "fileutils"
require "open3"
require "shellwords"
require "tmpdir"

# LLVM's unwinder, which takes a Rust panic up the stack, as a shared library
# for Linux with musl. std's shared library needs one under the name of GCC's,
# and a Linux with musl need not have GCC's, so ferro-std carries this one,
# and every Ferro gem links with it
# (gems/std/docs/contributors/design.md, "The unwinder on musl").
class FerroStdUnwinder
  # The file name std's shared library needs its unwinder under, by which
  # musl's loader knows a library.
  NAME = "libgcc_s.so.1"

  # What the gems' links call it, a name that no other library has, so that
  # the linker finds this one wherever a tool has it look for GCC's.
  LINK_NAME = "ferro_unwinder"

  # The linker's version script, which has the library export what GCC's does.
  EXPORTS = File.join(__dir__, "unwinder.map")

  # The unwinder of the toolchain whose libraries for the target are in
  # +target_libdir+, linked by +cc+, or +nil+ where the toolchain has none of
  # LLVM's, as where a distribution built std to use another.
  def self.of(target_libdir, cc)
    archive = File.join(target_libdir.to_s, "self-contained", "libunwind.a")
    new(archive:, cc:, folder: folder_in(Dir.pwd)) if File.file?(archive)
  end

  # The folder that the library goes in: one in the +build+ folder, or a
  # temporary one where that folder's path has a space, at which Cargo splits
  # RUSTFLAGS.
  def self.folder_in(build)
    build.match?(/\s/) ? Dir.mktmpdir(LINK_NAME) : File.join(build, LINK_NAME)
  end
  private_class_method :folder_in

  # [archive] The toolchain's static library of LLVM's unwinder.
  # [cc] The C compiler that links it, as a command line.
  # [folder] The folder of the build that the library goes in.
  # [run] Runs a command, and answers what it printed and its status.
  def initialize(archive:, cc:, folder:, run: Open3.method(:capture2e))
    @archive = archive
    @cc = cc
    @folder = folder
    @run = run
  end

  # The path of the shared library, which is linked the first time it is asked
  # for.
  def library
    @library ||= link(File.join(@folder, "lib#{LINK_NAME}.so"))
  end

  # The flags Cargo gives every crate. rustc puts a library that it is given
  # with <tt>-l</tt> ahead of the ones std asks for, GCC's unwinder among them.
  # So each crate's calls are this library's by the time the linker reads a
  # static copy of GCC's.
  def rustflags
    ["-L", "native=#{File.dirname(library)}", "-l", "dylib=#{LINK_NAME}"]
  end

  private def link(path)
    FileUtils.mkdir_p(@folder)
    output, status = @run.call(*@cc.shellsplit, "-shared", "-nostdlib", "-o", path,
      "-Wl,-soname,#{NAME}", "-Wl,--version-script,#{EXPORTS}", "-Wl,-s",
      "-Wl,--whole-archive", @archive, "-Wl,--no-whole-archive", "-lc")
    raise "#{@cc} didn't link #{@archive} as a shared library:\n#{output}" unless status.success?

    path
  end
end
