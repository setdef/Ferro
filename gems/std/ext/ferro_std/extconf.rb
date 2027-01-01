# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "mkmf"
require "rb_sys/mkmf"
require "digest"
require "tmpdir"
require_relative "toolchain"

# Every Ferro gem builds with one rustc, whose shared library of std this
# gem carries for all of them, and on Windows x64 for Rust's gnullvm
# target, so a build with anything else stops here, before Cargo runs
# (FerroStdToolchain).
toolchain = FerroStdToolchain.of
begin
  toolchain.check!
rescue FerroStdToolchain::Refused => e
  abort e.message
end

# Windows doesn't start a program at a path of 260 characters or more,
# and Cargo starts the extension's build script from below ./target: with
# a ./target of 227 characters, Cargo 1.100.1 failed to run it, "The
# system cannot find the path specified." So where ./target is more than
# 100 characters and the installer named no folder, Cargo builds in a
# short folder of the temporary folder named for the build folder, which
# the install removes with its other artifacts
# (docs/contributors/design/repository.md, "Long paths on Windows";
# ferro-dirs's extconf.rb says more).
short_target = nil
if Gem.win_platform? && !ENV.key?("RB_SYS_CARGO_TARGET_DIR") && File.join(Dir.pwd, "target").size > 100
  candidate = File.join(Dir.tmpdir, "ferro-#{Digest::SHA256.hexdigest(Dir.pwd)[0, 8]}")
  short_target = candidate if candidate.size <= 100 && candidate.match?(%r{\A[\w:/.~-]+\z})
end
# A Ruby that isn't a release refuses an extension whose ruby_abi_version
# answers another ABI version than its own, and the extension, which
# declares Ruby's C API itself, answers the one Ruby's configure wrote into
# config.h, where Ruby's headers read it, or 0 where there is none, as for
# a release (src/lib.rs).
config_h = File.join(RbConfig::CONFIG["rubyarchhdrdir"], "ruby", "config.h")
abi_version = File.read(config_h)[/^#define RUBY_ABI_VERSION (\d+)$/, 1]
create_rust_makefile("ferro/std/ferro_std") do |r|
  # --locked: build against the Cargo.lock shipped with the gem, and fail
  # rather than resolve a lock of its own.
  r.extra_cargo_args += ["--locked"]
  # rb_sys passes these after its own, to the extension's crate alone,
  # since they follow `cargo rustc --`.
  r.extra_rustc_args += toolchain.rustc_args
  # What the system needs of every crate, which Cargo reads before it takes
  # the extension's arguments, and which its build scripts need too.
  r.extra_rustflags += toolchain.target_flags
  r.target = toolchain.target if toolchain.target
  r.env["FERRO_STD_RUBY_ABI_VERSION"] = abi_version if abi_version
  if short_target
    r.env["RB_SYS_CARGO_TARGET_DIR"] = short_target
    r.rubygems_clean_dirs += [short_target]
  end
end

# The system's loader looks for std's shared library in the extension's
# folder, so make copies the library beside the extension, and make
# install puts it where it puts the extension, in a RubyGems install and in
# the repository's lib/ alike. The copy is in the build folder, which a
# RubyGems install's clean of Cargo's folders leaves alone.
std = File.expand_path(toolchain.std)
notices = toolchain.notices.write("licenses")
notices << File.join(__dir__, "LICENSE-libunwind.txt") if toolchain.unwinder
File.open("Makefile", "a") do |makefile|
  makefile.puts <<~MAKE

    # Rust's standard library as a shared library, beside the extension
    # (extconf.rb).
    FERRO_STD_LIB = #{std}
    FERRO_STD_NAME = #{File.basename(std)}

    ferro-std-lib: $(DLLIB)
    \t$(Q) $(COPY) "$(FERRO_STD_LIB)" .

    install-so: ferro-std-lib

    install-ferro-std-lib: install-so
    \t$(ECHO) installing $(FERRO_STD_NAME) to $(RUBYARCHDIR)
    \t$(Q) $(MAKEDIRS) $(RUBYARCHDIR)
    \t$(INSTALL_PROG) $(FERRO_STD_NAME) $(RUBYARCHDIR)

    all: ferro-std-lib
    install: install-ferro-std-lib

    # The notices for the libraries that the gem carries, beside them.
    install-ferro-std-notices:
    \t$(ECHO) installing license notices to $(RUBYARCHDIR)/licenses
    \t$(Q) $(MAKEDIRS) $(RUBYARCHDIR)/licenses
    \t$(INSTALL_DATA) #{notices.map { |file| %("#{file}") }.join(' ')} $(RUBYARCHDIR)/licenses

    install-so: install-ferro-std-notices
  MAKE

  if toolchain.unwinder
    # LLVM's unwinder, which std's library needs, and the extension that loads
    # the system's in its place where there is one (system_unwinder.c), beside
    # ferro-std's extension.
    loader = "ferro_std_system_unwinder.#{RbConfig::CONFIG['DLEXT']}"
    makefile.puts <<~MAKE

      #{FerroStdUnwinder::NAME}: $(DLLIB)
      \t$(Q) $(COPY) "#{toolchain.unwinder.library}" $@

      #{loader}: $(srcdir)/system_unwinder.c
      \t$(ECHO) compiling $(@)
      \t$(Q) $(CC) -O2 -Wall -Wextra -fPIC $(CPPFLAGS) -isystem "$(arch_hdrdir)" -isystem "$(hdrdir)" -shared -o $@ "$<"

      install-so: #{FerroStdUnwinder::NAME}

      install-ferro-std-unwinder: install-so #{loader}
      \t$(ECHO) installing #{FerroStdUnwinder::NAME} and #{loader} to $(RUBYARCHDIR)
      \t$(INSTALL_PROG) #{FerroStdUnwinder::NAME} #{loader} $(RUBYARCHDIR)

      all: #{FerroStdUnwinder::NAME} #{loader}
      install: install-ferro-std-unwinder
    MAKE
  end

  next unless Gem.win_platform?

  # The extension that loads each DLL a Ferro gem carries beside its
  # extension, std's first (load_library.c), which goes beside them too. The
  # compiler that links ferro-std's own extension compiles it, so that the
  # build needs no other. It takes no -Werror, since an install has whatever
  # compiler the machine has, and the repository's strict compile fails on a
  # warning it reads (tasks/cargo_output.rb). Ruby's headers are system
  # headers, so that a warning is about load_library.c alone.
  loader = "ferro_std_load_library.#{RbConfig::CONFIG['DLEXT']}"
  makefile.puts <<~MAKE

    #{loader}: $(srcdir)/load_library.c
    \t$(ECHO) compiling $(@)
    \t$(Q) #{toolchain.linker || '$(CC)'} -O2 -Wall -Wextra $(CPPFLAGS) -isystem "$(arch_hdrdir)" -isystem "$(hdrdir)" -shared -o $@ "$<" -L"#{RbConfig::CONFIG['libdir']}" $(LIBRUBYARG_SHARED)

    install-ferro-std-load-library: install-so #{loader}
    \t$(ECHO) installing #{loader} to $(RUBYARCHDIR)
    \t$(INSTALL_PROG) #{loader} $(RUBYARCHDIR)

    all: #{loader}
    install: install-ferro-std-load-library
  MAKE
end
