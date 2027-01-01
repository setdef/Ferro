# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Zlib OR Apache-2.0 OR MIT
#++

require "yaml"
require_relative "lib/ferro/objc2_uniform_type_identifiers/version"
require_relative "../../tasks/packaged_files"

Gem::Specification.new do |spec|
  spec.name = "ferro-objc2_uniform_type_identifiers"
  spec.version = Ferro::Objc2UniformTypeIdentifiers::VERSION
  spec.authors = ["Kerrick Long"]
  spec.email = ["me@kerricklong.com"]

  spec.summary = "objc2-uniform-type-identifiers, Rust's interface to Apple's file types, as one shared library for every Ferro gem"
  spec.description = <<~DESCRIPTION.tr("\n", " ").strip
    ferro-objc2_uniform_type_identifiers carries
    objc2-uniform-type-identifiers, the Rust crate that asks Apple's
    Uniform Type Identifiers what type a file has, as a shared library,
    so the Ferro gems a Ruby process loads on macOS can run on one copy
    of it. It does not yet bind any of objc2-uniform-type-identifiers's
    items. On Linux and Windows, where no Ferro gem uses
    objc2-uniform-type-identifiers, it installs with nothing to compile.
  DESCRIPTION
  spec.licenses = ["Zlib", "Apache-2.0", "MIT"]
  spec.homepage = "https://github.com/setdef/Ferro/tree/trunk/gems/objc2_uniform_type_identifiers"
  spec.required_ruby_version = ">= 4.0"
  spec.required_rubygems_version = ">= 3.3.11"

  spec.metadata["allowed_push_host"] = "https://rubygems.org"
  spec.metadata["source_code_uri"] = "https://github.com/setdef/Ferro/tree/trunk/gems/objc2_uniform_type_identifiers"
  spec.metadata["changelog_uri"] = "https://github.com/setdef/Ferro/blob/trunk/gems/objc2_uniform_type_identifiers/CHANGELOG.md"
  spec.metadata["documentation_uri"] = "https://ferro.setdef.com/docs/objc2_uniform_type_identifiers/"
  spec.metadata["rubygems_mfa_required"] = "true"
  spec.metadata["objc2_uniform_type_identifiers_version"] = "0.3.2"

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
  spec.extensions = ["ext/ferro_objc2_uniform_type_identifiers/extconf.rb"]

  # Each Ferro gem whose copy of a crate the extension uses, at the releases
  # needs.yml allows, one of which extconf.rb builds against
  # (docs/contributors/design/repository.md, "A gem that depends on another
  # gem").
  YAML.safe_load_file(File.join(__dir__, "ext", "ferro_objc2_uniform_type_identifiers", "needs.yml")).each do |name, requirement|
    spec.add_dependency name, requirement
  end
  spec.add_dependency "rb_sys", "~> 0.9.129"
end
