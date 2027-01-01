# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "fileutils"
require_relative "notices"

# Rust's notices for its standard library, which ferro-std carries: those
# that the toolchain holding the library has in its documentation, where
# rustc's component installs them. They list each crate the library is built
# from with its license and its notices, and copying them keeps them in step
# with the rustc that built it
# (gems/std/docs/contributors/design.md, "License notices").
class FerroStdStdNotices
  # The name that a gem which carries the library gives the toolchain's
  # COPYRIGHT-library.html.
  FILE = "LICENSE-RUST-STANDARD-LIBRARY.html"

  # The licenses of the parts of the library that Rust's own, Apache-2.0 or
  # MIT, doesn't cover, as the toolchain's notices name them: Unicode's tables
  # in core, and compiler-builtins' code from LLVM.
  LICENSES = %w[Unicode-3.0 LLVM-exception].freeze

  # [doc] The toolchain's documentation folder, <tt>share/doc/rust</tt>.
  def initialize(doc)
    @doc = doc
  end

  # Where the toolchain has its notices for the library.
  def source
    File.join(@doc, "COPYRIGHT-library.html")
  end

  # Where it has the text of each of LICENSES, by the license.
  def texts
    LICENSES.to_h { |license| [license, File.join(@doc, "licenses", "#{license}.txt")] }
  end

  # Whether the toolchain has all of them. A distribution may leave its
  # documentation out.
  def whole?
    [source, *texts.values].all? { |file| File.file?(file) }
  end

  # Writes the notices into +folder+ with the list of them, as an install from
  # source has them beside the extension, and answers the files' paths.
  def write(folder)
    FileUtils.rm_rf(folder)
    FileUtils.mkdir_p(folder)
    list = File.join(folder, FerroStdNotices::FILE)
    File.binwrite(list, "# Third-party notices\n#{section}")
    return [list] unless whole?

    copies = { source => FILE, **texts.to_h { |license, file| [file, "#{license}.txt"] } }
    [list, *copies.map { |file, name| File.join(folder, name).tap { |copy| FileUtils.cp(file, copy) } }]
  end

  # The section on the library in the gem's list of notices, which is beside
  # FILE.
  def section
    return absent unless whole?

    <<~MARKDOWN

      ## Rust's standard library

      License: Apache-2.0 OR MIT, with the exceptions #{FILE} lists

      The gem carries Rust's standard library beside each extension, as the
      Rust toolchain that compiled the extension holds it. #{FILE},
      beside this file, is that toolchain's own notices for the library:
      the license of each part of it, and each crate it is built from with
      its license, authors, and notices.
    MARKDOWN
  end

  private def absent
    <<~MARKDOWN

      ## Rust's standard library

      License: Apache-2.0 OR MIT, with exceptions

      The gem carries Rust's standard library beside its extension, as the
      Rust toolchain that compiled the extension holds it. That toolchain
      has no notices for the library in #{@doc}.
      The toolchain that rustup installs has them, in
      share/doc/rust/COPYRIGHT-library.html.
    MARKDOWN
  end
end
