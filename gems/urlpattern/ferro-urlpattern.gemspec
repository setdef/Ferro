# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require_relative "lib/ferro/urlpattern/version"

Gem::Specification.new do |spec|
  spec.name = "ferro-urlpattern"
  spec.version = Ferro::Urlpattern::VERSION
  spec.authors = ["Kerrick Long"]
  spec.email = ["me@kerricklong.com"]

  spec.summary = "URLPattern for Ruby: urlpattern, bound one to one"
  spec.description = <<~DESCRIPTION.tr("\n", " ").strip
    ferro-urlpattern matches URLs against patterns such as
    /users/:id, as the URLPattern web standard defines them. It binds the
    Rust urlpattern crate one to one.
  DESCRIPTION
  spec.licenses = ["MIT"]
  spec.homepage = "https://github.com/setdef/Ferro/tree/trunk/gems/urlpattern"
  spec.required_ruby_version = ">= 4.0"
  spec.required_rubygems_version = ">= 3.3.11"

  spec.metadata["allowed_push_host"] = "https://rubygems.org"
  spec.metadata["source_code_uri"] = "https://github.com/setdef/Ferro/tree/trunk/gems/urlpattern"
  spec.metadata["changelog_uri"] = "https://github.com/setdef/Ferro/blob/trunk/gems/urlpattern/CHANGELOG.md"
  spec.metadata["rubygems_mfa_required"] = "true"
  spec.metadata["urlpattern_version"] = "0.6.0"

  # Ship what an installed app loads, what compiles the native extension
  # against its pinned dependencies, and the license texts. The patched
  # magnus that Cargo.toml and Cargo.lock name is in vendor/magnus_urlpattern,
  # which vendor/patched_crates.rb writes and git ignores, so the gemspec
  # adds its files, and adds its Cargo.toml even when nothing wrote it, so
  # gem build fails without it (docs/contributors/design/repository.md,
  # "A crate patched in vendor/").
  packaged = %w[lib sig ext vendor Cargo.toml Cargo.lock Cargo.lock.license README.rdoc CHANGELOG.md LICENSES]
  patched = Dir.glob("vendor/magnus_urlpattern/**/*", File::FNM_DOTMATCH, base: __dir__).select do |file|
    File.file?(File.join(__dir__, file))
  end
  listed = IO.popen(["git", "ls-files", "-z", "--", *packaged], chdir: __dir__, err: IO::NULL) do |ls|
    ls.readlines("\x0", chomp: true)
  end
  spec.files = listed | ["vendor/magnus_urlpattern/Cargo.toml", *patched]
  spec.require_paths = ["lib"]
  spec.rdoc_options = ["--main", "README.rdoc", "--exclude", "\\Alib/ferro/urlpattern/internal/"]
  # RDoc 8.1 reads the doc comments on the signatures, all but those of
  # what Ruby keeps internal.
  spec.extra_rdoc_files = %w[README.rdoc CHANGELOG.md] +
    spec.files.grep(%r{\Asig/.*\.rbs\z}).grep_v(%r{/(?:native|internal)(?:_[a-z0-9_]+)?\.rbs\z})
  spec.extensions = ["ext/ferro_urlpattern/extconf.rb"]

  spec.add_dependency "ferro-url", "~> 0.15"
  spec.add_dependency "rb_sys", "~> 0.9.129"
end
