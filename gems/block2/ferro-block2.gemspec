# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require "yaml"
require_relative "lib/ferro/block2/version"

Gem::Specification.new do |spec|
  spec.name = "ferro-block2"
  spec.version = Ferro::Block2::VERSION
  spec.authors = ["Kerrick Long"]
  spec.email = ["me@kerricklong.com"]

  spec.summary = "block2, Rust's closures as Apple's C blocks, as one shared library for every Ferro gem"
  spec.description = <<~DESCRIPTION.tr("\n", " ").strip
    ferro-block2 carries block2, the Rust crate that makes Apple's C
    blocks from Rust closures and calls the blocks Apple's APIs hand
    out, as a shared library, so the Ferro gems a Ruby process loads on
    macOS can run on one copy of it. It does not yet bind any of
    block2's items. On Linux and Windows, where no Ferro gem uses
    block2, it installs with nothing to compile.
  DESCRIPTION
  spec.licenses = ["MIT"]
  spec.homepage = "https://github.com/setdef/Ferro/tree/trunk/gems/block2"
  spec.required_ruby_version = ">= 4.0"
  spec.required_rubygems_version = ">= 3.3.11"

  spec.metadata["allowed_push_host"] = "https://rubygems.org"
  spec.metadata["source_code_uri"] = "https://github.com/setdef/Ferro/tree/trunk/gems/block2"
  spec.metadata["changelog_uri"] = "https://github.com/setdef/Ferro/blob/trunk/gems/block2/CHANGELOG.md"
  spec.metadata["documentation_uri"] = "https://ferro.setdef.com/docs/block2/"
  spec.metadata["rubygems_mfa_required"] = "true"
  spec.metadata["block2_version"] = "0.6.2"

  # Ship what an installed app loads, what compiles the native extension
  # against its pinned dependencies, and the license texts.
  packaged = %w[lib sig ext Cargo.toml Cargo.lock Cargo.lock.license README.rdoc CHANGELOG.md LICENSES]
  spec.files = IO.popen(["git", "ls-files", "-z", "--", *packaged], chdir: __dir__, err: IO::NULL) do |ls|
    ls.readlines("\x0", chomp: true)
  end
  spec.require_paths = ["lib"]
  spec.rdoc_options = ["--main", "README.rdoc"]
  # RDoc 8.1 reads the doc comments on the signatures, all but those of
  # what Ruby keeps internal.
  spec.extra_rdoc_files = %w[README.rdoc CHANGELOG.md] +
    spec.files.grep(%r{\Asig/.*\.rbs\z}).grep_v(%r{/(?:native|internal)(?:_[a-z0-9_]+)?\.rbs\z})
  spec.extensions = ["ext/ferro_block2/extconf.rb"]

  # Each Ferro gem whose copy of a crate the extension uses, at the exact
  # version needs.yml lists, which extconf.rb builds against
  # (docs/contributors/adr/008.md).
  YAML.safe_load_file(File.join(__dir__, "ext", "ferro_block2", "needs.yml")).each do |name, version|
    spec.add_dependency name, "= #{version}"
  end
  spec.add_dependency "rb_sys", "~> 0.9.129"
end
