# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require "mkmf"
require "rb_sys/mkmf"
require "digest"
require "tmpdir"
require "yaml"

# The extension and urlpattern's shared library run on the shared library of
# std that ferro-std carries, so they build with ferro-std's toolchain. Both
# reach Ruby through magnus, whose shared library ferro-magnus carries, on
# the shared libraries of rb-sys and bytes that ferro-rb_sys and ferro-bytes
# carry. urlpattern's library takes url, regex, icu_properties, serde, and
# serde_core, and the crates below them, from the shared libraries that their
# gems carry. So they
# compile against the library crates of those gems and the patched magnus
# that ferro-magnus holds
# (gems/urlpattern/docs/contributors/design.md, "The crates"). Each gem
# needs.yml lists is the release it lists, beside this gem in a checkout of
# the repository, as Bundler makes of a git source, or else installed, as
# RubyGems installs a dependency before the gem that needs it. ferro-std's
# FerroStdNeeds finds a needed gem by that rule, so extconf.rb finds ferro-std
# by it first, to load the class
# (gems/std/docs/contributors/design.md, "Finding the gems a gem needs").
ferro_std = YAML.safe_load_file(File.join(__dir__, "needs.yml")).fetch("ferro-std")
std_dir = File.expand_path("../../../std", __dir__)
std_dir = Gem::Specification.find_by_name("ferro-std", "= #{ferro_std}").gem_dir unless File.file?(File.join(std_dir, "ferro-std.gemspec"))
require File.join(std_dir, "ext", "ferro_std", "toolchain")
require File.join(std_dir, "ext", "ferro_std", "needs")
needs = FerroStdNeeds.new("ferro-urlpattern", __dir__)
begin
  rb_sys_dir = needs.dir("ferro-rb_sys")
  bytes_dir = needs.dir("ferro-bytes")
  magnus_dir = needs.dir("ferro-magnus")
  serde_core_dir = needs.dir("ferro-serde_core")
  serde_dir = needs.dir("ferro-serde")
  smallvec_dir = needs.dir("ferro-smallvec")
  stable_deref_trait_dir = needs.dir("ferro-stable_deref_trait")
  zerofrom_dir = needs.dir("ferro-zerofrom")
  yoke_dir = needs.dir("ferro-yoke")
  zerovec_dir = needs.dir("ferro-zerovec")
  tinystr_dir = needs.dir("ferro-tinystr")
  litemap_dir = needs.dir("ferro-litemap")
  writeable_dir = needs.dir("ferro-writeable")
  zerotrie_dir = needs.dir("ferro-zerotrie")
  icu_locale_core_dir = needs.dir("ferro-icu_locale_core")
  potential_utf_dir = needs.dir("ferro-potential_utf")
  utf8_iter_dir = needs.dir("ferro-utf8_iter")
  icu_collections_dir = needs.dir("ferro-icu_collections")
  icu_provider_dir = needs.dir("ferro-icu_provider")
  icu_properties_data_dir = needs.dir("ferro-icu_properties_data")
  icu_properties_dir = needs.dir("ferro-icu_properties")
  percent_encoding_dir = needs.dir("ferro-percent_encoding")
  form_urlencoded_dir = needs.dir("ferro-form_urlencoded")
  idna_dir = needs.dir("ferro-idna")
  memchr_dir = needs.dir("ferro-memchr")
  regex_dir = needs.dir("ferro-regex")
  url_dir = needs.dir("ferro-url")
rescue FerroStdNeeds::Missing => e
  abort e.message
end

toolchain = FerroStdToolchain.of
begin
  toolchain.check!
rescue FerroStdToolchain::Refused => e
  abort "ferro-urlpattern builds with ferro-std #{ferro_std}'s toolchain. #{e.message}"
end

# magnus's path in this workspace is hashed into the names of its symbols,
# so the patched magnus goes where ferro-magnus holds it
# (gems/magnus/docs/contributors/design.md, "magnus's path").
gem_dir = File.expand_path("../..", __dir__)
require File.join(rb_sys_dir, "ext", "ferro_rb_sys", "library_crate")
FerroRbSysLibraryCrate.new.write(gem_dir)
{
  File.join(bytes_dir, "ext", "ferro_bytes_dylib") => "ext/ferro_bytes_dylib",
  File.join(magnus_dir, "ext", "ferro_magnus_dylib") => "ext/ferro_magnus_dylib",
  File.join(magnus_dir, "vendor", "magnus_magnus") => "vendor/magnus_magnus",
  File.join(serde_core_dir, "ext", "ferro_serde_core_dylib") => "ext/ferro_serde_core_dylib",
  File.join(serde_dir, "ext", "ferro_serde_dylib") => "ext/ferro_serde_dylib",
  File.join(smallvec_dir, "ext", "ferro_smallvec_dylib") => "ext/ferro_smallvec_dylib",
  File.join(stable_deref_trait_dir, "ext", "ferro_stable_deref_trait_dylib") => "ext/ferro_stable_deref_trait_dylib",
  File.join(zerofrom_dir, "ext", "ferro_zerofrom_dylib") => "ext/ferro_zerofrom_dylib",
  File.join(yoke_dir, "ext", "ferro_yoke_dylib") => "ext/ferro_yoke_dylib",
  File.join(zerovec_dir, "ext", "ferro_zerovec_dylib") => "ext/ferro_zerovec_dylib",
  File.join(tinystr_dir, "ext", "ferro_tinystr_dylib") => "ext/ferro_tinystr_dylib",
  File.join(litemap_dir, "ext", "ferro_litemap_dylib") => "ext/ferro_litemap_dylib",
  File.join(writeable_dir, "ext", "ferro_writeable_dylib") => "ext/ferro_writeable_dylib",
  File.join(zerotrie_dir, "ext", "ferro_zerotrie_dylib") => "ext/ferro_zerotrie_dylib",
  File.join(icu_locale_core_dir, "ext", "ferro_icu_locale_core_dylib") => "ext/ferro_icu_locale_core_dylib",
  File.join(potential_utf_dir, "ext", "ferro_potential_utf_dylib") => "ext/ferro_potential_utf_dylib",
  File.join(utf8_iter_dir, "ext", "ferro_utf8_iter_dylib") => "ext/ferro_utf8_iter_dylib",
  File.join(icu_collections_dir, "ext", "ferro_icu_collections_dylib") => "ext/ferro_icu_collections_dylib",
  File.join(icu_provider_dir, "ext", "ferro_icu_provider_dylib") => "ext/ferro_icu_provider_dylib",
  File.join(icu_properties_data_dir, "ext", "ferro_icu_properties_data_dylib") => "ext/ferro_icu_properties_data_dylib",
  File.join(icu_properties_dir, "ext", "ferro_icu_properties_dylib") => "ext/ferro_icu_properties_dylib",
  File.join(percent_encoding_dir, "ext", "ferro_percent_encoding_dylib") => "ext/ferro_percent_encoding_dylib",
  File.join(form_urlencoded_dir, "ext", "ferro_form_urlencoded_dylib") => "ext/ferro_form_urlencoded_dylib",
  File.join(form_urlencoded_dir, "ext", "ferro_form_urlencoded_core") => "ext/ferro_form_urlencoded_core",
  File.join(idna_dir, "ext", "ferro_idna_dylib") => "ext/ferro_idna_dylib",
  File.join(memchr_dir, "ext", "ferro_memchr_dylib") => "ext/ferro_memchr_dylib",
  File.join(regex_dir, "ext", "ferro_regex_dylib") => "ext/ferro_regex_dylib",
  File.join(url_dir, "ext", "ferro_url_dylib") => "ext/ferro_url_dylib",
  File.join(url_dir, "ext", "ferro_url_core") => "ext/ferro_url_core",
}.each { |source, folder| FerroRbSysLibraryCrate.new(source:, folder:).write(gem_dir) }

# --locked: build against the Cargo.lock shipped with the gem, the versions
# the repository tested, and fail rather than resolve newer ones.
#
#
# rb_sys's Makefile hands every RbConfig::CONFIG entry to rb-sys's build
# script as RBCONFIG_<key> (rb_sys 0.9.130, cargo_builder.rb,
# rb_config_env), which reads one before RbConfig itself. Windows' names
# for environment variables ignore case, so keys that differ only in case,
# as CPPFLAGS and cppflags do, arrive as one variable with either value.
# There bindgen got an empty CPPFLAGS and lost RubyInstaller's
# -DSIZEOF_RB_LEN_T=8, binding Ruby 4.1's 64-bit lengths as 32 bits
# (docs/contributors/design/repository.md, "Builds"). rb_sys writes no
# Makefile line for a nil value (mkmf.rb, env_line), and an entry the
# Makefile leaves out, rb-sys reads from RbConfig.
if Gem.win_platform?
  ambiguous = RbConfig::CONFIG.keys.group_by(&:downcase).values.select { |keys| keys.size > 1 }.flatten
end
# gcc-ar, which archives the C code that rb-sys's build script compiles,
# fails on a path of 260 characters or more, as MinGW's tools have no
# long-path support. So where ./target is more than 100 characters and
# the installer named no folder, Cargo builds in a short folder of the
# temporary folder named for the build folder, which the install removes
# with its other artifacts (docs/contributors/design/repository.md, "Long
# paths on Windows"; ferro-dirs's extconf.rb says more).
short_target = nil
if Gem.win_platform? && !ENV.key?("RB_SYS_CARGO_TARGET_DIR") && File.join(Dir.pwd, "target").size > 100
  candidate = File.join(Dir.tmpdir, "ferro-#{Digest::SHA256.hexdigest(Dir.pwd)[0, 8]}")
  short_target = candidate if candidate.size <= 100 && candidate.match?(%r{\A[\w:/.~-]+\z})
end
create_rust_makefile("ferro/urlpattern/ferro_urlpattern") do |r|
  r.extra_cargo_args += ["--locked"]
  # rb_sys passes these after its own, to the extension's crate alone,
  # since they follow `cargo rustc --`.
  r.extra_rustc_args += toolchain.rustc_args
  # The shared libraries' crates are crates the extension depends on, which
  # those arguments don't reach, and rustc links a dylib with std as a
  # shared library only when told to
  # (gems/rb_sys/docs/contributors/design.md, "How the libraries are
  # linked").
  r.extra_rustflags += toolchain.rustflags
  r.target = toolchain.target if toolchain.target
  ambiguous&.each { |key| r.env["RBCONFIG_#{key}"] = nil }
  if short_target
    r.env["RB_SYS_CARGO_TARGET_DIR"] = short_target
    r.rubygems_clean_dirs += [short_target]
  end
end

# The system's loader looks for urlpattern's shared library in the
# extension's folder, so make copies the library beside the extension, and
# make install puts it where it puts the extension, in a RubyGems install
# and in the repository's lib/ alike. The copy is in the build folder,
# which a RubyGems install's clean of Cargo's folders leaves alone. Cargo
# leaves the library where it leaves the extension, under the name Cargo
# gives a dylib, since the crate is a path package. rb-sys's library stays
# where ferro-rb_sys put it.
File.open("Makefile", "a") do |makefile|
  makefile.puts <<~MAKE

    # urlpattern as a shared library, beside the extension
    # (extconf.rb).
    FERRO_URLPATTERN_DYLIB_NAME = $(SOEXT_PREFIX)ferro_urlpattern_dylib.$(SOEXT)
    FERRO_URLPATTERN_DYLIB = $(RUSTLIBDIR)/$(FERRO_URLPATTERN_DYLIB_NAME)

    ferro-urlpattern-dylib: $(DLLIB)
    \t$(Q) $(COPY) "$(FERRO_URLPATTERN_DYLIB)" .

    install-so: ferro-urlpattern-dylib

    install-ferro-urlpattern-dylib: install-so
    \t$(ECHO) installing $(FERRO_URLPATTERN_DYLIB_NAME) to $(RUBYARCHDIR)
    \t$(Q) $(MAKEDIRS) $(RUBYARCHDIR)
    \t$(INSTALL_PROG) $(FERRO_URLPATTERN_DYLIB_NAME) $(RUBYARCHDIR)

    all: ferro-urlpattern-dylib
    install: install-ferro-urlpattern-dylib
  MAKE
end
