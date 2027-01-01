# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "yaml"
require_relative "lib/ferro/time/version"
require_relative "../../tasks/packaged_files"

Gem::Specification.new do |spec|
  spec.name = "ferro-time"
  spec.version = Ferro::Time::VERSION
  spec.authors = ["Kerrick Long"]
  spec.email = ["me@kerricklong.com"]

  spec.summary = "Dates, times, offsets, and durations for Ruby: time, bound one to one"
  spec.description = <<~DESCRIPTION.tr("\n", " ").strip
    ferro-time parses, formats, and computes dates, times of day, UTC
    offsets, and durations in Ruby by the rules of the Rust time crate,
    bound one to one, so Ruby code accepts and writes the timestamps a Rust
    program does. It reads and writes RFC 3339, RFC 2822, ISO 8601, and
    format descriptions of your choosing, with the crate's error messages.
  DESCRIPTION
  spec.licenses = ["MIT", "Apache-2.0"]
  spec.homepage = "https://github.com/setdef/Ferro/tree/trunk/gems/time"
  spec.required_ruby_version = ">= 4.0"
  spec.required_rubygems_version = ">= 3.3.11"

  spec.metadata["allowed_push_host"] = "https://rubygems.org"
  spec.metadata["source_code_uri"] = "https://github.com/setdef/Ferro/tree/trunk/gems/time"
  spec.metadata["changelog_uri"] = "https://github.com/setdef/Ferro/blob/trunk/gems/time/CHANGELOG.md"
  spec.metadata["documentation_uri"] = "https://ferro.setdef.com/docs/time/"
  spec.metadata["rubygems_mfa_required"] = "true"
  spec.metadata["time_version"] = "0.3.55"

  # Ship what an installed app loads, what compiles the native extension
  # against its pinned dependencies, and the license texts. The patched
  # time-macros that Cargo.toml and Cargo.lock name is in
  # vendor/time_macros_time, which vendor/patched_crates.rb writes and git
  # ignores, so the gemspec adds its files, and adds its Cargo.toml even when
  # nothing wrote it, so gem build fails without it
  # (docs/contributors/design/repository.md, "A crate patched in vendor/").
  # The library crates and the patched magnus that extconf.rb writes into
  # ext/ and vendor/ come from the gems needs.yml lists, so the gem leaves
  # them out.
  packaged = %w[lib sig ext vendor Cargo.toml Cargo.lock Cargo.lock.license README.rdoc CHANGELOG.md LICENSES LICENSE-MIT]
  folder = "vendor/time_macros_time"
  patched = Dir.glob("#{folder}/**/*", File::FNM_DOTMATCH, base: __dir__).select do |file|
    File.file?(File.join(__dir__, file))
  end
  listed = PackagedFiles.under(__dir__, packaged)
  spec.files = listed | ["#{folder}/Cargo.toml"] | patched
  spec.require_paths = ["lib"]
  spec.rdoc_options = ["--main", "README.rdoc", "--exclude", "\\Alib/ferro/time/internal/"]
  # RDoc 8.1 reads the doc comments on the signatures, all but those of
  # the extension's Native module and of what Ruby keeps internal.
  spec.extra_rdoc_files = %w[README.rdoc CHANGELOG.md] +
    spec.files.grep(%r{\Asig/.*\.rbs\z}).grep_v(%r{/(?:native|internal)(?:_[a-z0-9_]+)?\.rbs\z})
  spec.extensions = ["ext/ferro_time/extconf.rb"]

  # Each Ferro gem whose copy of a crate the extension and library use, at
  # the releases needs.yml allows, one of which extconf.rb builds against
  # (docs/contributors/design/repository.md, "A gem that depends on another
  # gem").
  YAML.safe_load_file(File.join(__dir__, "ext", "ferro_time", "needs.yml")).each do |name, requirement|
    spec.add_dependency name, requirement
  end
  spec.add_dependency "rb_sys", "~> 0.9.129"
end
