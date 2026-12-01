# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require_relative "lib/ferro/url/version"

Gem::Specification.new do |spec|
  spec.name = "ferro-url"
  spec.version = Ferro::Url::VERSION
  spec.authors = ["Kerrick Long"]
  spec.email = ["me@kerricklong.com"]

  spec.summary = "WHATWG URLs for Ruby: url, bound one to one"
  spec.description = <<~DESCRIPTION.tr("\n", " ").strip
    ferro-url parses, resolves, and changes URLs in Ruby by the WHATWG URL
    Standard, as browsers do, through the Rust url crate, bound one to one.
    It also reads and writes the application/x-www-form-urlencoded text of
    query strings and HTML form bodies.
  DESCRIPTION
  spec.licenses = ["MIT", "Apache-2.0"]
  spec.homepage = "https://github.com/setdef/Ferro/tree/trunk/gems/url"
  spec.required_ruby_version = ">= 4.0"
  spec.required_rubygems_version = ">= 3.3.11"

  spec.metadata["allowed_push_host"] = "https://rubygems.org"
  spec.metadata["source_code_uri"] = "https://github.com/setdef/Ferro/tree/trunk/gems/url"
  spec.metadata["changelog_uri"] = "https://github.com/setdef/Ferro/blob/trunk/gems/url/CHANGELOG.md"
  spec.metadata["rubygems_mfa_required"] = "true"
  spec.metadata["url_version"] = "2.5.9"
  spec.metadata["form_urlencoded_version"] = "1.2.3"

  # Ship what an installed app loads, what compiles the native extension
  # against its pinned dependencies (vendor holds the patched magnus that
  # Cargo.toml and Cargo.lock name), and the license texts.
  packaged = %w[lib sig ext vendor Cargo.toml Cargo.lock Cargo.lock.license README.rdoc CHANGELOG.md LICENSES]
  spec.files = IO.popen(["git", "ls-files", "-z", "--", *packaged], chdir: __dir__, err: IO::NULL) do |ls|
    ls.readlines("\x0", chomp: true)
  end
  spec.require_paths = ["lib"]
  spec.rdoc_options = ["--main", "README.rdoc", "--exclude", "\\Alib/ferro/url/internal/"]
  # RDoc 8.1 reads the doc comments on the signatures, all but those of
  # the extension's Native module and of what Ruby keeps internal.
  spec.extra_rdoc_files = %w[README.rdoc CHANGELOG.md] +
    spec.files.grep(%r{\Asig/.*\.rbs\z}).grep_v(%r{/(?:native|internal)(?:_[a-z0-9_]+)?\.rbs\z})
  spec.extensions = ["ext/ferro_url/extconf.rb"]

  spec.add_dependency "rb_sys", "~> 0.9.129"
end
