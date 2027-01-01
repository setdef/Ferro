# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0
#++

require "yaml"
require_relative "lib/ferro/dpi/version"
require_relative "../../tasks/packaged_files"

Gem::Specification.new do |spec|
  spec.name = "ferro-dpi"
  spec.version = Ferro::Dpi::VERSION
  spec.authors = ["Kerrick Long"]
  spec.email = ["me@kerricklong.com"]

  spec.summary = "Physical and logical pixels for Ruby: dpi, bound one to one"
  spec.description = <<~DESCRIPTION.tr("\n", " ").strip
    ferro-dpi has positions, sizes, insets, and lengths on screen in physical
    or logical pixels, and converts between them at a screen's scale factor.
    It binds the Rust dpi crate, which tao, muda, and tray-icon use, one to one,
    and holds it as a shared library that other Ferro gems' extensions use.
  DESCRIPTION
  spec.licenses = ["Apache-2.0"]
  spec.homepage = "https://github.com/setdef/Ferro/tree/trunk/gems/dpi"
  spec.required_ruby_version = ">= 4.0"
  spec.required_rubygems_version = ">= 3.3.11"

  spec.metadata["allowed_push_host"] = "https://rubygems.org"
  spec.metadata["source_code_uri"] = "https://github.com/setdef/Ferro/tree/trunk/gems/dpi"
  spec.metadata["changelog_uri"] = "https://github.com/setdef/Ferro/blob/trunk/gems/dpi/CHANGELOG.md"
  spec.metadata["documentation_uri"] = "https://ferro.setdef.com/docs/dpi/"
  spec.metadata["rubygems_mfa_required"] = "true"
  spec.metadata["dpi_version"] = "0.1.2"

  # Ship what an installed app loads, what compiles the native extension
  # against its pinned dependencies, and the license texts.
  packaged = %w[lib sig ext Cargo.toml Cargo.lock Cargo.lock.license README.rdoc CHANGELOG.md LICENSES]
  spec.files = PackagedFiles.under(__dir__, packaged)
  spec.require_paths = ["lib"]
  spec.rdoc_options = ["--main", "README.rdoc", "--exclude", "\\Alib/ferro/dpi/internal/"]
  # RDoc 8.1 reads the doc comments on the signatures, all but those of
  # the extension's Native module and of what Ruby keeps internal.
  spec.extra_rdoc_files = %w[README.rdoc CHANGELOG.md] +
    spec.files.grep(%r{\Asig/.*\.rbs\z}).grep_v(%r{/(?:native|internal)(?:_[a-z0-9_]+)?\.rbs\z})
  spec.extensions = ["ext/ferro_dpi/extconf.rb"]

  # Each Ferro gem whose copy of a crate the extension or dpi's library
  # uses, at the releases needs.yml allows, one of which extconf.rb builds
  # against (docs/contributors/design/repository.md, "A gem that depends on
  # another gem").
  YAML.safe_load_file(File.join(__dir__, "ext", "ferro_dpi", "needs.yml")).each do |name, requirement|
    spec.add_dependency name, requirement
  end
  spec.add_dependency "rb_sys", "~> 0.9.129"
end
