# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0 OR Zlib
#++

require "yaml"
require_relative "lib/ferro/raw_window_handle/version"
require_relative "../../tasks/packaged_files"

Gem::Specification.new do |spec|
  spec.name = "ferro-raw_window_handle"
  spec.version = Ferro::RawWindowHandle::VERSION
  spec.authors = ["Kerrick Long"]
  spec.email = ["me@kerricklong.com"]

  spec.summary = "Window handles for Ruby: raw-window-handle, bound one to one"
  spec.description = <<~DESCRIPTION.tr("\n", " ").strip
    ferro-raw_window_handle has a Ruby class for each kind of window and
    display handle that Rust's windowing and graphics crates pass each other,
    such as a Windows HWND or an X11 window ID, so that one gem's window can
    be another gem's parent. It binds the Rust raw-window-handle crate one to
    one, and holds it as a shared library that other Ferro gems' extensions
    use.
  DESCRIPTION
  spec.licenses = ["MIT", "Apache-2.0", "Zlib"]
  spec.homepage = "https://github.com/setdef/Ferro/tree/trunk/gems/raw_window_handle"
  spec.required_ruby_version = ">= 4.0"
  spec.required_rubygems_version = ">= 3.3.11"

  spec.metadata["allowed_push_host"] = "https://rubygems.org"
  spec.metadata["source_code_uri"] = "https://github.com/setdef/Ferro/tree/trunk/gems/raw_window_handle"
  spec.metadata["changelog_uri"] = "https://github.com/setdef/Ferro/blob/trunk/gems/raw_window_handle/CHANGELOG.md"
  spec.metadata["documentation_uri"] = "https://ferro.setdef.com/docs/raw_window_handle/"
  spec.metadata["rubygems_mfa_required"] = "true"
  spec.metadata["raw_window_handle_version"] = "0.6.2"

  # Ship what an installed app loads, what compiles the native extension
  # against its pinned dependencies, and the license texts.
  packaged = %w[lib sig ext Cargo.toml Cargo.lock Cargo.lock.license README.rdoc CHANGELOG.md LICENSES LICENSE-MIT]
  spec.files = PackagedFiles.under(__dir__, packaged)
  spec.require_paths = ["lib"]
  spec.rdoc_options = ["--main", "README.rdoc", "--exclude", "\\Alib/ferro/raw_window_handle/internal/"]
  # RDoc 8.1 reads the doc comments on the signatures, all but those of
  # the extension's Native module and of what Ruby keeps internal.
  spec.extra_rdoc_files = %w[README.rdoc CHANGELOG.md] +
    spec.files.grep(%r{\Asig/.*\.rbs\z}).grep_v(%r{/(?:native|internal)(?:_[a-z0-9_]+)?\.rbs\z})
  spec.extensions = ["ext/ferro_raw_window_handle/extconf.rb"]

  # Each Ferro gem whose copy of a crate the extension or
  # raw-window-handle's library uses, at the releases needs.yml allows, one
  # of which extconf.rb builds against
  # (docs/contributors/design/repository.md, "A gem that depends on another
  # gem").
  YAML.safe_load_file(File.join(__dir__, "ext", "ferro_raw_window_handle", "needs.yml")).each do |name, requirement|
    spec.add_dependency name, requirement
  end
  spec.add_dependency "rb_sys", "~> 0.9.129"
end
