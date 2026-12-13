# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require_relative "lib/ferro/dirs/version"

Gem::Specification.new do |spec|
  spec.name = "ferro-dirs"
  spec.version = Ferro::Dirs::VERSION
  spec.authors = ["Kerrick Long"]
  spec.email = ["me@kerricklong.com"]

  spec.summary = "The user's standard folders for Ruby: dirs, bound one to one"
  spec.description = <<~DESCRIPTION.tr("\n", " ").strip
    ferro-dirs finds where the current user's configuration, cache, data,
    and other files belong on Linux, macOS, and Windows: the XDG base and
    user directories on Linux, the Standard Directories on macOS, and the
    Known Folders on Windows. It binds the Rust dirs crate one to one.
  DESCRIPTION
  spec.licenses = ["MIT", "Apache-2.0"]
  spec.homepage = "https://github.com/setdef/Ferro/tree/trunk/gems/dirs"
  spec.required_ruby_version = ">= 4.0"
  spec.required_rubygems_version = ">= 3.3.11"

  spec.metadata["allowed_push_host"] = "https://rubygems.org"
  spec.metadata["source_code_uri"] = "https://github.com/setdef/Ferro/tree/trunk/gems/dirs"
  spec.metadata["changelog_uri"] = "https://github.com/setdef/Ferro/blob/trunk/gems/dirs/CHANGELOG.md"
  spec.metadata["rubygems_mfa_required"] = "true"
  spec.metadata["dirs_version"] = "7.0.0"

  # Ship what an installed app loads, what compiles the native extension
  # against its pinned dependencies, and the license texts. The patched
  # magnus that Cargo.toml and Cargo.lock name is in vendor/magnus_dirs,
  # which vendor/patched_crates.rb writes and git ignores, so the gemspec
  # adds its files, and adds its Cargo.toml even when nothing wrote it, so
  # gem build fails without it (docs/contributors/design/repository.md,
  # "A crate patched in vendor/").
  packaged = %w[lib sig ext vendor Cargo.toml Cargo.lock Cargo.lock.license README.rdoc CHANGELOG.md LICENSES]
  patched = Dir.glob("vendor/magnus_dirs/**/*", File::FNM_DOTMATCH, base: __dir__).select do |file|
    File.file?(File.join(__dir__, file))
  end
  listed = IO.popen(["git", "ls-files", "-z", "--", *packaged], chdir: __dir__, err: IO::NULL) do |ls|
    ls.readlines("\x0", chomp: true)
  end
  spec.files = listed | ["vendor/magnus_dirs/Cargo.toml", *patched]
  spec.require_paths = ["lib"]
  spec.rdoc_options = ["--main", "README.rdoc", "--exclude", "\\Alib/ferro/dirs/internal/"]
  # RDoc 8.1 reads the doc comments on the signatures, all but those of
  # what Ruby keeps internal.
  spec.extra_rdoc_files = %w[README.rdoc CHANGELOG.md] +
    spec.files.grep(%r{\Asig/.*\.rbs\z}).grep_v(%r{/(?:native|internal)(?:_[a-z0-9_]+)?\.rbs\z})
  spec.extensions = ["ext/ferro_dirs/extconf.rb"]

  spec.add_dependency "rb_sys", "~> 0.9.129"
end
