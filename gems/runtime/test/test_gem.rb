# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"
require_relative "../ext/ferro_runtime/toolchain"

# The gem builds with the toolchain the repository pins, under the license
# of the crates it carries.
class TestGem < Minitest::Test
  include RuntimeSuite

  SPEC = Gem::Specification.load(File.join(ROOT, "ferro-runtime.gemspec"))
  MISE = File.read(File.expand_path("../../mise.toml", ROOT))

  def test_extconf_builds_with_the_rustc_mise_pins
    assert_equal MISE[/^rust = "([^"]+)"$/, 1], FerroRuntimeToolchain::RUST
  end

  def test_extconf_names_the_llvm_mingw_mise_pins
    assert_equal MISE[/^\[tools\."http:llvm-mingw"\]\nversion = "([^"]+)"$/, 1], FerroRuntimeToolchain::LLVM_MINGW
  end

  def test_the_gem_takes_magnus_and_rb_syss_license_and_ruby_4
    assert_equal %w[MIT], SPEC.licenses
    assert_equal Gem::Requirement.new(">= 4.0"), SPEC.required_ruby_version
    assert_equal "true", SPEC.metadata.fetch("rubygems_mfa_required")
  end
end
