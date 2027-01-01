# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "yaml"
require_relative "lib/ferro/idna/version"
require_relative "../../tasks/packaged_files"

Gem::Specification.new do |spec|
  spec.name = "ferro-idna"
  spec.version = Ferro::Idna::VERSION
  spec.authors = ["Kerrick Long"]
  spec.email = ["me@kerricklong.com"]

  spec.summary = "Internationalized domain names for Ruby: idna, bound one to one"
  spec.description = <<~DESCRIPTION.tr("\n", " ").strip
    ferro-idna converts internationalized domain names between the Unicode
    form people read and the ASCII form DNS looks up, by Unicode's UTS #46
    and the WHATWG URL Standard, as browsers do. It binds the Rust idna
    crate one to one: domain to ASCII and back, every UTS #46 option, and
    Punycode.
  DESCRIPTION
  spec.licenses = ["MIT", "Apache-2.0"]
  spec.homepage = "https://github.com/setdef/Ferro/tree/trunk/gems/idna"
  spec.required_ruby_version = ">= 4.0"
  spec.required_rubygems_version = ">= 3.3.11"

  spec.metadata["allowed_push_host"] = "https://rubygems.org"
  spec.metadata["source_code_uri"] = "https://github.com/setdef/Ferro/tree/trunk/gems/idna"
  spec.metadata["changelog_uri"] = "https://github.com/setdef/Ferro/blob/trunk/gems/idna/CHANGELOG.md"
  spec.metadata["documentation_uri"] = "https://ferro.setdef.com/docs/idna/"
  spec.metadata["rubygems_mfa_required"] = "true"
  spec.metadata["idna_version"] = "1.1.0"

  # Ship what an installed app loads, what compiles the native extension
  # against its pinned dependencies, and the license texts. The library
  # crates and the patched magnus that extconf.rb writes into ext/ and
  # vendor/ come from the gems needs.yml lists, so the gem leaves them out.
  packaged = %w[lib sig ext Cargo.toml Cargo.lock Cargo.lock.license README.rdoc CHANGELOG.md LICENSES LICENSE-MIT]
  spec.files = PackagedFiles.under(__dir__, packaged)
  spec.require_paths = ["lib"]
  spec.rdoc_options = ["--main", "README.rdoc", "--exclude", "\\Alib/ferro/idna/internal/"]
  # RDoc 8.1 reads the doc comments on the signatures, all but those of
  # the extension's Native module and of what Ruby keeps internal.
  spec.extra_rdoc_files = %w[README.rdoc CHANGELOG.md] +
    spec.files.grep(%r{\Asig/.*\.rbs\z}).grep_v(%r{/(?:native|internal)(?:_[a-z0-9_]+)?\.rbs\z})
  spec.extensions = ["ext/ferro_idna/extconf.rb"]

  # Each Ferro gem whose copy of a crate the extension and library use, at
  # the releases needs.yml allows, one of which extconf.rb builds against
  # (docs/contributors/design/repository.md, "A gem that depends on another
  # gem").
  YAML.safe_load_file(File.join(__dir__, "ext", "ferro_idna", "needs.yml")).each do |name, requirement|
    spec.add_dependency name, requirement
  end
  spec.add_dependency "rb_sys", "~> 0.9.129"
end
