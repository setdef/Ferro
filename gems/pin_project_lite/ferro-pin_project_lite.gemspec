# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0 OR MIT
#++

require "yaml"
require_relative "lib/ferro/pin_project_lite/version"
require_relative "../../tasks/packaged_files"

Gem::Specification.new do |spec|
  spec.name = "ferro-pin_project_lite"
  spec.version = Ferro::PinProjectLite::VERSION
  spec.authors = ["Kerrick Long"]
  spec.email = ["me@kerricklong.com"]

  spec.summary = "pin-project-lite, Rust's pin_project! macro, as one shared library for every Ferro gem"
  spec.description = <<~DESCRIPTION.tr("\n", " ").strip
    ferro-pin_project_lite carries pin-project-lite, the Rust crate of the
    pin_project! macro, as a shared library, so Ferro gems whose Rust uses it on
    Linux and macOS build against one copy. The crate's one item is a macro, so
    there is nothing to call from Ruby. On Windows, where no Ferro gem uses
    pin-project-lite, it installs with nothing to compile.
  DESCRIPTION
  spec.licenses = ["Apache-2.0", "MIT"]
  spec.homepage = "https://github.com/setdef/Ferro/tree/trunk/gems/pin_project_lite"
  spec.required_ruby_version = ">= 4.0"
  spec.required_rubygems_version = ">= 3.3.11"

  spec.metadata["allowed_push_host"] = "https://rubygems.org"
  spec.metadata["source_code_uri"] = "https://github.com/setdef/Ferro/tree/trunk/gems/pin_project_lite"
  spec.metadata["changelog_uri"] = "https://github.com/setdef/Ferro/blob/trunk/gems/pin_project_lite/CHANGELOG.md"
  spec.metadata["documentation_uri"] = "https://ferro.setdef.com/docs/pin_project_lite/"
  spec.metadata["rubygems_mfa_required"] = "true"
  spec.metadata["pin_project_lite_version"] = "0.2.19"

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
  spec.extensions = ["ext/ferro_pin_project_lite/extconf.rb"]

  # Each Ferro gem whose copy of a crate the extension uses, at the releases
  # needs.yml allows, one of which extconf.rb builds against
  # (docs/contributors/design/repository.md, "A gem that depends on another
  # gem").
  YAML.safe_load_file(File.join(__dir__, "ext", "ferro_pin_project_lite", "needs.yml")).each do |name, requirement|
    spec.add_dependency name, requirement
  end
  spec.add_dependency "rb_sys", "~> 0.9.129"
end
