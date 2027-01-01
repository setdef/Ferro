# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Unicode-3.0
#++

require "yaml"
require_relative "lib/ferro/icu_properties_data/version"
require_relative "../../tasks/packaged_files"

Gem::Specification.new do |spec|
  spec.name = "ferro-icu_properties_data"
  spec.version = Ferro::IcuPropertiesData::VERSION
  spec.authors = ["Kerrick Long"]
  spec.email = ["me@kerricklong.com"]

  spec.summary = "icu_properties_data, ICU4X's data of Unicode character properties, as a shared library for Ferro gems"
  spec.description = <<~DESCRIPTION.tr("\n", " ").strip
    ferro-icu_properties_data carries icu_properties_data, the Rust crate
    of the Unicode character property data that ICU4X's icu_properties
    compiles in, as a shared library that other Ferro gems build against.
    It does not yet bind any of icu_properties_data's items.
  DESCRIPTION
  spec.licenses = ["Unicode-3.0"]
  spec.homepage = "https://github.com/setdef/Ferro/tree/trunk/gems/icu_properties_data"
  spec.required_ruby_version = ">= 4.0"
  spec.required_rubygems_version = ">= 3.3.11"

  spec.metadata["allowed_push_host"] = "https://rubygems.org"
  spec.metadata["source_code_uri"] = "https://github.com/setdef/Ferro/tree/trunk/gems/icu_properties_data"
  spec.metadata["changelog_uri"] = "https://github.com/setdef/Ferro/blob/trunk/gems/icu_properties_data/CHANGELOG.md"
  spec.metadata["documentation_uri"] = "https://ferro.setdef.com/docs/icu_properties_data/"
  spec.metadata["rubygems_mfa_required"] = "true"
  spec.metadata["icu_properties_data_version"] = "2.4.0"

  # Ship what an installed app loads, what compiles the native extension
  # against its pinned dependencies, and the license texts.
  packaged = %w[lib sig ext Cargo.toml Cargo.lock Cargo.lock.license README.rdoc CHANGELOG.md LICENSES]
  spec.files = PackagedFiles.under(__dir__, packaged)
  spec.require_paths = ["lib"]
  spec.rdoc_options = ["--main", "README.rdoc"]
  # RDoc 8.1 reads the doc comments on the signatures, all but those of
  # what Ruby keeps internal.
  spec.extra_rdoc_files = %w[README.rdoc CHANGELOG.md] +
    spec.files.grep(%r{\Asig/.*\.rbs\z}).grep_v(%r{/(?:native|internal)(?:_[a-z0-9_]+)?\.rbs\z})
  spec.extensions = ["ext/ferro_icu_properties_data/extconf.rb"]

  # Each Ferro gem whose copy of a crate the extension uses, at the releases
  # needs.yml allows, one of which extconf.rb builds against
  # (docs/contributors/design/repository.md, "A gem that depends on another
  # gem").
  YAML.safe_load_file(File.join(__dir__, "ext", "ferro_icu_properties_data", "needs.yml")).each do |name, requirement|
    spec.add_dependency name, requirement
  end
  spec.add_dependency "rb_sys", "~> 0.9.129"
end
