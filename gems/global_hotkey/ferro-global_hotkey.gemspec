# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0 OR MIT
#++

require_relative "lib/ferro/global_hotkey/version"

Gem::Specification.new do |spec|
  spec.name = "ferro-global_hotkey"
  spec.version = Ferro::GlobalHotkey::VERSION
  spec.authors = ["Kerrick Long"]
  spec.email = ["me@kerricklong.com"]

  spec.summary = "Global hotkeys for Ruby: global-hotkey, bound one to one"
  spec.description = <<~DESCRIPTION.tr("\n", " ").strip
    ferro-global_hotkey registers system-wide keyboard shortcuts from Ruby
    and reports each press and release, whichever program has focus, on
    macOS, Windows, and Linux with an X11 server. It binds the Rust
    global-hotkey crate one to one: shortcuts read from text or built from
    modifiers and keys, a manager that registers them with the system, and
    events from a channel or a block.
  DESCRIPTION
  spec.licenses = ["Apache-2.0", "MIT"]
  spec.homepage = "https://github.com/setdef/Ferro/tree/trunk/gems/global_hotkey"
  spec.required_ruby_version = ">= 4.0"
  spec.required_rubygems_version = ">= 3.3.11"

  spec.metadata["allowed_push_host"] = "https://rubygems.org"
  spec.metadata["source_code_uri"] = "https://github.com/setdef/Ferro/tree/trunk/gems/global_hotkey"
  spec.metadata["changelog_uri"] = "https://github.com/setdef/Ferro/blob/trunk/gems/global_hotkey/CHANGELOG.md"
  spec.metadata["rubygems_mfa_required"] = "true"
  spec.metadata["global_hotkey_version"] = "0.11.0"

  # Ship what an installed app loads, what compiles the native extension
  # against its pinned dependencies, and the license texts. The patched
  # magnus that Cargo.toml and Cargo.lock name is in vendor/magnus_global_hotkey,
  # which vendor/patched_crates.rb writes and git ignores, so the gemspec
  # adds its files, and adds its Cargo.toml even when nothing wrote it, so
  # gem build fails without it (docs/contributors/design/repository.md,
  # "A crate patched in vendor/").
  packaged = %w[lib sig ext vendor Cargo.toml Cargo.lock Cargo.lock.license README.rdoc CHANGELOG.md LICENSES]
  patched = Dir.glob("vendor/magnus_global_hotkey/**/*", File::FNM_DOTMATCH, base: __dir__).select do |file|
    File.file?(File.join(__dir__, file))
  end
  listed = IO.popen(["git", "ls-files", "-z", "--", *packaged], chdir: __dir__, err: IO::NULL) do |ls|
    ls.readlines("\x0", chomp: true)
  end
  spec.files = listed | ["vendor/magnus_global_hotkey/Cargo.toml", *patched]
  spec.require_paths = ["lib"]
  spec.rdoc_options = ["--main", "README.rdoc", "--exclude", "\\Alib/ferro/global_hotkey/internal/"]
  # RDoc 8.1 reads the doc comments on the signatures, all but those of
  # the extension's Native module and of what Ruby keeps internal.
  spec.extra_rdoc_files = %w[README.rdoc CHANGELOG.md] +
    spec.files.grep(%r{\Asig/.*\.rbs\z}).grep_v(%r{/(?:native|internal)(?:_[a-z0-9_]+)?\.rbs\z})
  spec.extensions = ["ext/ferro_global_hotkey/extconf.rb"]

  spec.add_dependency "rb_sys", "~> 0.9.129"
end
