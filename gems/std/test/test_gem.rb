# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# std's version is the release of rustc that every Ferro gem builds with,
# which mise.toml pins. The gem names it where a tool reads it (metadata),
# where the build checks it (FerroStdToolchain), and where a user reads it
# (README). They must agree.
class TestGem < Minitest::Test
  ROOT = StdSuite::ROOT
  SPEC = Gem::Specification.load(File.join(ROOT, "ferro-std.gemspec"))

  # rustc's release, as mise.toml pins it.
  PINNED = File.read(File.expand_path("../../../mise.toml", __dir__))[/^rust = "([^"]+)"$/, 1]

  def test_the_metadata_names_the_pinned_rustc
    assert_equal PINNED, SPEC.metadata.fetch("std_version")
  end

  def test_the_build_checks_for_the_pinned_rustc
    assert_equal PINNED, FerroStdToolchain::RUST
  end

  def test_the_readme_names_that_std
    assert_includes File.read(File.join(ROOT, "README.rdoc")), "std #{PINNED}"
  end

  # llvm-mingw's clang links the extension on Windows x64.
  def test_the_build_names_the_pinned_llvm_mingw
    pinned = File.read(File.expand_path("../../../mise.toml", __dir__))[/\[tools\."http:llvm-mingw"\]\nversion = "([^"]+)"/, 1]

    assert_equal pinned, FerroStdToolchain::LLVM_MINGW
  end

  def test_the_gem_takes_stds_licenses_and_ruby_4
    assert_equal %w[Apache-2.0 MIT], SPEC.licenses.sort
    assert_equal Gem::Requirement.new(">= 4.0"), SPEC.required_ruby_version
    assert_equal "true", SPEC.metadata.fetch("rubygems_mfa_required")
  end
end
