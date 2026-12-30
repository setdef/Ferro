# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Unicode-3.0
#++

require "yaml"
require_relative "lib/ferro/icu_provider/version"

Gem::Specification.new do |spec|
  spec.name = "ferro-icu_provider"
  spec.version = Ferro::IcuProvider::VERSION
  spec.authors = ["Kerrick Long"]
  spec.email = ["me@kerricklong.com"]

  spec.summary = "icu_provider, ICU4X's Rust crate of data providers, as a shared library for Ferro gems"
  spec.description = <<~DESCRIPTION.tr("\n", " ").strip
    ferro-icu_provider carries icu_provider, the Rust crate of the traits and
    types through which ICU4X's libraries load Unicode and locale data, as a
    shared library, which other Ferro gems build against. It does not yet
    bind any of icu_provider's items.
  DESCRIPTION
  spec.licenses = ["Unicode-3.0"]
  spec.homepage = "https://github.com/setdef/Ferro/tree/trunk/gems/icu_provider"
  spec.required_ruby_version = ">= 4.0"
  spec.required_rubygems_version = ">= 3.3.11"

  spec.metadata["allowed_push_host"] = "https://rubygems.org"
  spec.metadata["source_code_uri"] = "https://github.com/setdef/Ferro/tree/trunk/gems/icu_provider"
  spec.metadata["changelog_uri"] = "https://github.com/setdef/Ferro/blob/trunk/gems/icu_provider/CHANGELOG.md"
  spec.metadata["documentation_uri"] = "https://ferro.setdef.com/docs/icu_provider/"
  spec.metadata["rubygems_mfa_required"] = "true"
  spec.metadata["icu_provider_version"] = "2.4.0"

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
  spec.extensions = ["ext/ferro_icu_provider/extconf.rb"]

  # Each Ferro gem whose copy of a crate the extension uses, at the exact
  # version needs.yml lists, which extconf.rb builds against
  # (docs/contributors/adr/008.md).
  YAML.safe_load_file(File.join(__dir__, "ext", "ferro_icu_provider", "needs.yml")).each do |name, version|
    spec.add_dependency name, "= #{version}"
  end
  spec.add_dependency "rb_sys", "~> 0.9.129"
end
