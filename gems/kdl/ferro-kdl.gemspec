# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0
#++

require_relative "lib/ferro/kdl/version"

Gem::Specification.new do |spec|
  spec.name = "ferro-kdl"
  spec.version = Ferro::Kdl::VERSION
  spec.authors = ["Kerrick Long"]
  spec.email = ["me@kerricklong.com"]

  spec.summary = "KDL documents for Ruby: kdl, bound one to one"
  spec.description = <<~DESCRIPTION.tr("\n", " ").strip
    ferro-kdl reads KDL, a document language for configuration and data
    exchange, and writes it back exactly as it was read, with its comments,
    spacing, and number formats kept. It binds the Rust kdl crate one to
    one: it reads, changes, and makes documents, nodes, and entries, formats
    a document, reads and writes Ruby's data as KDL through the crate's
    serde modules, and raises the crate's own error, with the span of each
    fault, for text that is not KDL. The crate's v1 and v1-fallback features,
    which read KDL version 1, are offered at install.
  DESCRIPTION
  spec.licenses = ["Apache-2.0"]
  spec.homepage = "https://github.com/setdef/Ferro/tree/trunk/gems/kdl"
  spec.required_ruby_version = ">= 4.0"
  spec.required_rubygems_version = ">= 3.3.11"

  spec.metadata["allowed_push_host"] = "https://rubygems.org"
  spec.metadata["source_code_uri"] = "https://github.com/setdef/Ferro/tree/trunk/gems/kdl"
  spec.metadata["changelog_uri"] = "https://github.com/setdef/Ferro/blob/trunk/gems/kdl/CHANGELOG.md"
  spec.metadata["rubygems_mfa_required"] = "true"
  spec.metadata["kdl_version"] = "6.7.1"

  # Ship what an installed app loads, what compiles the native extension
  # against its pinned dependencies, and the license texts. The patched
  # magnus that Cargo.toml and Cargo.lock name is in vendor/magnus_kdl,
  # which vendor/patched_crates.rb writes and git ignores, so the gemspec
  # adds its files, and adds its Cargo.toml even when nothing wrote it, so
  # gem build fails without it (docs/contributors/design/repository.md,
  # "A crate patched in vendor/").
  packaged = %w[lib sig ext vendor Cargo.toml Cargo.lock Cargo.lock.license README.rdoc CHANGELOG.md LICENSES NOTICE NOTICE.license]
  patched = Dir.glob("vendor/magnus_kdl/**/*", File::FNM_DOTMATCH, base: __dir__).select do |file|
    File.file?(File.join(__dir__, file))
  end
  listed = IO.popen(["git", "ls-files", "-z", "--", *packaged], chdir: __dir__, err: IO::NULL) do |ls|
    ls.readlines("\x0", chomp: true)
  end
  spec.files = listed | ["vendor/magnus_kdl/Cargo.toml", *patched]
  spec.require_paths = ["lib"]
  spec.rdoc_options = ["--main", "README.rdoc", "--exclude", "\\Alib/ferro/kdl/internal/"]
  # RDoc 8.1 reads the doc comments on the signatures, all but those of
  # the extension's Native module and of what Ruby keeps internal.
  spec.extra_rdoc_files = %w[README.rdoc CHANGELOG.md] +
    spec.files.grep(%r{\Asig/.*\.rbs\z}).grep_v(%r{/(?:native|internal)(?:_[a-z0-9_]+)?\.rbs\z})
  spec.extensions = ["ext/ferro_kdl/extconf.rb"]

  spec.add_dependency "rb_sys", "~> 0.9.129"
end
