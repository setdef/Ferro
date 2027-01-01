# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "yaml"
require_relative "lib/ferro/unicode_width/version"
require_relative "../../tasks/packaged_files"

Gem::Specification.new do |spec|
  spec.name = "ferro-unicode_width"
  spec.version = Ferro::UnicodeWidth::VERSION
  spec.authors = ["Kerrick Long"]
  spec.email = ["me@kerricklong.com"]

  spec.summary = "unicode-width 0.1, Rust's terminal widths of text, as one shared library for every Ferro gem"
  spec.description = <<~DESCRIPTION.tr("\n", " ").strip
    ferro-unicode_width carries unicode-width 0.1.14, the Rust crate that
    says how many terminal columns text takes, as a shared library, so Ferro
    gems a Ruby process loads can run on one copy of it. unicode-width
    0.1.14 is not the crate's latest release: the crates in Ferro's gems
    that share it require 0.1. It does not yet bind any of unicode-width's
    items.
  DESCRIPTION
  spec.licenses = ["MIT", "Apache-2.0"]
  spec.homepage = "https://github.com/setdef/Ferro/tree/trunk/gems/unicode_width"
  spec.required_ruby_version = ">= 4.0"
  spec.required_rubygems_version = ">= 3.3.11"

  spec.metadata["allowed_push_host"] = "https://rubygems.org"
  spec.metadata["source_code_uri"] = "https://github.com/setdef/Ferro/tree/trunk/gems/unicode_width"
  spec.metadata["changelog_uri"] = "https://github.com/setdef/Ferro/blob/trunk/gems/unicode_width/CHANGELOG.md"
  spec.metadata["documentation_uri"] = "https://ferro.setdef.com/docs/unicode_width/"
  spec.metadata["rubygems_mfa_required"] = "true"
  spec.metadata["unicode_width_version"] = "0.1.14"

  # Ship what an installed app loads, what compiles the native extension
  # against its pinned dependencies, and the license texts.
  packaged = %w[lib sig ext Cargo.toml Cargo.lock Cargo.lock.license README.rdoc CHANGELOG.md LICENSES LICENSE-MIT]
  spec.files = PackagedFiles.under(__dir__, packaged)
  spec.require_paths = ["lib"]
  spec.rdoc_options = ["--main", "README.rdoc"]
  # RDoc 8.1 reads the doc comments on the signatures, all but those of
  # what Ruby keeps internal.
  spec.extra_rdoc_files = %w[README.rdoc CHANGELOG.md] +
    spec.files.grep(%r{\Asig/.*\.rbs\z}).grep_v(%r{/(?:native|internal)(?:_[a-z0-9_]+)?\.rbs\z})
  spec.extensions = ["ext/ferro_unicode_width/extconf.rb"]

  # Each Ferro gem whose copy of a crate the extension uses, at the releases
  # needs.yml allows, one of which extconf.rb builds against
  # (docs/contributors/design/repository.md, "A gem that depends on another
  # gem").
  YAML.safe_load_file(File.join(__dir__, "ext", "ferro_unicode_width", "needs.yml")).each do |name, requirement|
    spec.add_dependency name, requirement
  end
  spec.add_dependency "rb_sys", "~> 0.9.129"
end
