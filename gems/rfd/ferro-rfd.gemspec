# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require "yaml"
require_relative "lib/ferro/rfd/version"
require_relative "../../tasks/packaged_files"

Gem::Specification.new do |spec|
  spec.name = "ferro-rfd"
  spec.version = Ferro::Rfd::VERSION
  spec.authors = ["Kerrick Long"]
  spec.email = ["me@kerricklong.com"]

  spec.summary = "Native file and message dialogs for Ruby: rfd, bound one to one"
  spec.description = <<~DESCRIPTION.tr("\n", " ").strip
    ferro-rfd shows the system's dialogs from Ruby: open files, choose
    folders, choose where to save, and ask a question with buttons, on
    macOS, Windows, and Linux, where it asks the XDG desktop portal. It
    binds the Rust rfd crate one to one, async dialogs and parent windows
    included, and Linux's GTK backends are a choice at install.
  DESCRIPTION
  spec.licenses = ["MIT"]
  spec.homepage = "https://github.com/setdef/Ferro/tree/trunk/gems/rfd"
  spec.required_ruby_version = ">= 4.0"
  spec.required_rubygems_version = ">= 3.3.11"

  spec.metadata["allowed_push_host"] = "https://rubygems.org"
  spec.metadata["source_code_uri"] = "https://github.com/setdef/Ferro/tree/trunk/gems/rfd"
  spec.metadata["changelog_uri"] = "https://github.com/setdef/Ferro/blob/trunk/gems/rfd/CHANGELOG.md"
  spec.metadata["documentation_uri"] = "https://ferro.setdef.com/docs/rfd/"
  spec.metadata["rubygems_mfa_required"] = "true"
  spec.metadata["rfd_version"] = "0.18.0"

  # Ship what an installed app loads, what compiles the native extension
  # against its pinned dependencies, and the license texts.
  packaged = %w[lib sig ext Cargo.toml Cargo.lock Cargo.lock.license README.rdoc CHANGELOG.md LICENSES LICENSE-MIT]
  spec.files = PackagedFiles.under(__dir__, packaged)
  spec.require_paths = ["lib"]
  spec.rdoc_options = ["--main", "README.rdoc", "--exclude", "\\Alib/ferro/rfd/internal/"]
  # RDoc 8.1 reads the doc comments on the signatures, all but those of
  # the extension's Native module and of what Ruby keeps internal.
  spec.extra_rdoc_files = %w[README.rdoc CHANGELOG.md] +
    spec.files.grep(%r{\Asig/.*\.rbs\z}).grep_v(%r{/(?:native|internal)(?:_[a-z0-9_]+)?\.rbs\z})
  spec.extensions = ["ext/ferro_rfd/extconf.rb"]

  # Each Ferro gem whose copy of a crate the extension or rfd's library
  # uses, at the releases needs.yml allows, one of which extconf.rb builds
  # against (docs/contributors/design/repository.md, "A gem that depends on
  # another gem").
  YAML.safe_load_file(File.join(__dir__, "ext", "ferro_rfd", "needs.yml")).each do |name, requirement|
    spec.add_dependency name, requirement
  end
  spec.add_dependency "rb_sys", "~> 0.9.129"
end
