# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "mkmf"
require "rb_sys/mkmf"

# The extension links ferro-runtime's shared library, so it builds as the
# runtime's build file says, from the runtime this gem depends on: the one
# --with-ferro-runtime-dir names, else the one beside the gem in a checkout
# of the repository, as Bundler makes of a git source, else the installed
# one at RUNTIME, which RubyGems installs first
# (gems/runtime/docs/contributors/design.md, "A gem that links the
# library"). The build stops with a rustc other than the one that built
# the runtime.
RUNTIME = "0.1.0"
gem = File.expand_path("../..", __dir__)
sibling = File.expand_path("../runtime", gem)
runtime = if with_config("ferro-runtime-dir") then File.expand_path(with_config("ferro-runtime-dir"))
elsif File.file?(File.join(sibling, "ferro-runtime.gemspec")) then sibling
else Gem::Specification.find_all_by_name("ferro-runtime", "= #{RUNTIME}").first&.gem_dir
end
abort "ferro-url builds on ferro-runtime #{RUNTIME}, which is not installed. Install it first." unless runtime
require File.join(runtime, "ext", "ferro_runtime", "build")

build = FerroRuntimeBuild.new(runtime)
begin
  build.check!
  build.share(gem)
rescue FerroRuntimeBuild::Refused => e
  abort e.message
end

# --enable-test-hooks: the repository's own compiles pass it
# (tasks/compile.rake), to build the hooks its tests read (the test-hooks
# feature in Cargo.toml). The hooks are off unless the installer passes
# the option (gem install -- --enable-test-hooks, a Bundler build config,
# or CONFIGURE_ARGS reach mkmf), which only the repository's own build
# does (.agents/skills/bind-crate/SKILL.md, Test hooks).
create_rust_makefile("ferro/url/ferro_url") do |r|
  build.configure(r)
  r.features += ["test-hooks"] if enable_config("test-hooks", false)
end
build.finish_makefile!
