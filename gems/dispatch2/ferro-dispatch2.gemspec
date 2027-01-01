# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Zlib OR Apache-2.0 OR MIT
#++

require "yaml"
require_relative "lib/ferro/dispatch2/version"
require_relative "../../tasks/packaged_files"

Gem::Specification.new do |spec|
  spec.name = "ferro-dispatch2"
  spec.version = Ferro::Dispatch2::VERSION
  spec.authors = ["Kerrick Long"]
  spec.email = ["me@kerricklong.com"]

  spec.summary = "dispatch2, Rust's interface to Apple's Grand Central Dispatch, as one shared library for every Ferro gem"
  spec.description = <<~DESCRIPTION.tr("\n", " ").strip
    ferro-dispatch2 carries dispatch2, the Rust crate that runs work on
    the queues of Apple's Grand Central Dispatch, as a shared library,
    so the Ferro gems a Ruby process loads on macOS can run on one copy
    of it. It does not yet bind any of dispatch2's items. On Linux and
    Windows, where no Ferro gem uses dispatch2, it installs with nothing
    to compile.
  DESCRIPTION
  spec.licenses = ["Zlib", "Apache-2.0", "MIT"]
  spec.homepage = "https://github.com/setdef/Ferro/tree/trunk/gems/dispatch2"
  spec.required_ruby_version = ">= 4.0"
  spec.required_rubygems_version = ">= 3.3.11"

  spec.metadata["allowed_push_host"] = "https://rubygems.org"
  spec.metadata["source_code_uri"] = "https://github.com/setdef/Ferro/tree/trunk/gems/dispatch2"
  spec.metadata["changelog_uri"] = "https://github.com/setdef/Ferro/blob/trunk/gems/dispatch2/CHANGELOG.md"
  spec.metadata["documentation_uri"] = "https://ferro.setdef.com/docs/dispatch2/"
  spec.metadata["rubygems_mfa_required"] = "true"
  spec.metadata["dispatch2_version"] = "0.3.1"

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
  spec.extensions = ["ext/ferro_dispatch2/extconf.rb"]

  # Each Ferro gem whose copy of a crate the extension uses, at the releases
  # needs.yml allows, one of which extconf.rb builds against
  # (docs/contributors/design/repository.md, "A gem that depends on another
  # gem").
  YAML.safe_load_file(File.join(__dir__, "ext", "ferro_dispatch2", "needs.yml")).each do |name, requirement|
    spec.add_dependency name, requirement
  end
  spec.add_dependency "rb_sys", "~> 0.9.129"
end
