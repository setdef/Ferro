# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "yaml"
require_relative "lib/ferro/crossbeam_channel/version"
require_relative "../../tasks/packaged_files"

Gem::Specification.new do |spec|
  spec.name = "ferro-crossbeam_channel"
  spec.version = Ferro::CrossbeamChannel::VERSION
  spec.authors = ["Kerrick Long"]
  spec.email = ["me@kerricklong.com"]

  spec.summary = "crossbeam-channel, Rust's channels between threads, as one shared library for every Ferro gem"
  spec.description = <<~DESCRIPTION.tr("\n", " ").strip
    ferro-crossbeam_channel carries crossbeam-channel, the Rust crate of
    channels that many threads send to and receive from, as a shared library,
    so Ferro gems whose Rust uses it build against one copy. It does not yet
    bind any of crossbeam-channel's items.
  DESCRIPTION
  spec.licenses = ["MIT", "Apache-2.0"]
  spec.homepage = "https://github.com/setdef/Ferro/tree/trunk/gems/crossbeam_channel"
  spec.required_ruby_version = ">= 4.0"
  spec.required_rubygems_version = ">= 3.3.11"

  spec.metadata["allowed_push_host"] = "https://rubygems.org"
  spec.metadata["source_code_uri"] = "https://github.com/setdef/Ferro/tree/trunk/gems/crossbeam_channel"
  spec.metadata["changelog_uri"] = "https://github.com/setdef/Ferro/blob/trunk/gems/crossbeam_channel/CHANGELOG.md"
  spec.metadata["documentation_uri"] = "https://ferro.setdef.com/docs/crossbeam_channel/"
  spec.metadata["rubygems_mfa_required"] = "true"
  spec.metadata["crossbeam_channel_version"] = "0.5.17"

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
  spec.extensions = ["ext/ferro_crossbeam_channel/extconf.rb"]

  # Each Ferro gem whose copy of a crate the extension uses, at the releases
  # needs.yml allows, one of which extconf.rb builds against
  # (docs/contributors/design/repository.md, "A gem that depends on another
  # gem").
  YAML.safe_load_file(File.join(__dir__, "ext", "ferro_crossbeam_channel", "needs.yml")).each do |name, requirement|
    spec.add_dependency name, requirement
  end
  spec.add_dependency "rb_sys", "~> 0.9.129"
end
