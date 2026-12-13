# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require_relative "lib/ferro/usage_lib/version"

Gem::Specification.new do |spec|
  spec.name = "ferro-usage_lib"
  spec.version = Ferro::UsageLib::VERSION
  spec.authors = ["Kerrick Long"]
  spec.email = ["me@kerricklong.com"]

  spec.summary = "usage specs for Ruby: usage-lib, bound one to one"
  spec.description = <<~DESCRIPTION.tr("\n", " ").strip
    ferro-usage_lib parses a Ruby program's command line by a usage spec,
    the KDL file from which the usage CLI writes a program's help, man page,
    Markdown reference, and shell completions, so the program accepts what
    its documentation says. It binds the Rust usage-lib crate one to one:
    reading specs, parsing, help pages, renderers, and generators.
  DESCRIPTION
  spec.licenses = ["MIT"]
  spec.homepage = "https://github.com/setdef/Ferro/tree/trunk/gems/usage_lib"
  spec.required_ruby_version = ">= 4.0"
  spec.required_rubygems_version = ">= 3.3.11"

  spec.metadata["allowed_push_host"] = "https://rubygems.org"
  spec.metadata["source_code_uri"] = "https://github.com/setdef/Ferro/tree/trunk/gems/usage_lib"
  spec.metadata["changelog_uri"] = "https://github.com/setdef/Ferro/blob/trunk/gems/usage_lib/CHANGELOG.md"
  spec.metadata["rubygems_mfa_required"] = "true"
  spec.metadata["usage_lib_version"] = "7.6.0"

  # Ship what an installed app loads, what compiles the native extension
  # against its pinned dependencies, and the license texts. The patched
  # magnus that Cargo.toml and Cargo.lock name is in vendor/magnus_usage_lib,
  # which vendor/patched_crates.rb writes and git ignores, so the gemspec
  # adds its files, and adds its Cargo.toml even when nothing wrote it, so
  # gem build fails without it (docs/contributors/design/repository.md,
  # "A crate patched in vendor/").
  packaged = %w[lib sig ext vendor Cargo.toml Cargo.lock Cargo.lock.license README.rdoc CHANGELOG.md LICENSES]
  patched = Dir.glob("vendor/magnus_usage_lib/**/*", File::FNM_DOTMATCH, base: __dir__).select do |file|
    File.file?(File.join(__dir__, file))
  end
  listed = IO.popen(["git", "ls-files", "-z", "--", *packaged], chdir: __dir__, err: IO::NULL) do |ls|
    ls.readlines("\x0", chomp: true)
  end
  spec.files = listed | ["vendor/magnus_usage_lib/Cargo.toml", *patched]
  spec.require_paths = ["lib"]
  spec.rdoc_options = ["--main", "README.rdoc", "--no-skipping-tests", "--exclude", "\\Alib/ferro/usage_lib/internal/"]
  # RDoc 8.1 reads the doc comments on the signatures, all but those of
  # the extension's Native module and of what Ruby keeps internal.
  spec.extra_rdoc_files = %w[README.rdoc CHANGELOG.md] +
    spec.files.grep(%r{\Asig/.*\.rbs\z}).grep_v(%r{/(?:native|internal)(?:_[a-z0-9_]+)?\.rbs\z})
  spec.extensions = ["ext/ferro_usage_lib/extconf.rb"]

  spec.add_dependency "rb_sys", "~> 0.9.129"
end
