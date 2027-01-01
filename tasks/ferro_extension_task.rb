# frozen_string_literal: true

require "rb_sys/extensiontask"
require "shellwords"
require "stringio"
require_relative "cargo_output"

# rb_sys's extension task for a gem under gems/.
#
# rb_sys finds the crate, and the folder Cargo builds into, by running cargo
# metadata as it defines the tasks, once for each gem in every rake that
# loads them. The FerroGem says where the crate is, so this task answers
# rb_sys from it instead. It takes no gemspec: rake-compiler would stage
# the gemspec's files, which are relative to the gem, for native gems Ferro
# does not build.
class FerroExtensionTask < RbSys::ExtensionTask
  # What rb_sys reads of a crate's cargo metadata as it defines the tasks.
  Metadata = Data.define(:manifest_directory, :target_directory)

  # [gem] The FerroGem to compile.
  def initialize(gem, &)
    @ferro_gem = gem
    super(gem.extension_name, &)
  end

  # The crate's metadata, as Cargo would give it from the gem's workspace:
  # the Rakefile sets CARGO_TARGET_DIR, which Cargo resolves against the
  # folder it runs in.
  def cargo_metadata
    @cargo_metadata ||= Metadata.new(
      manifest_directory: File.expand_path(File.join(@ferro_gem.dir, @ferro_gem.crate)),
      target_directory: File.expand_path(ENV.fetch("CARGO_TARGET_DIR"), @ferro_gem.dir)
    )
  end

  # The files a rebuild depends on: the gem's crates, the extension's and
  # any other in its ext folder, with the files their build scripts read,
  # its Cargo and .cargo files, vendored ones included, the vendored
  # crates' sources (the patched magnus is compiled into the extension),
  # and nothing of another gem.
  # rb_sys's own list globs **/Cargo.{toml,lock} and **/.cargo/**/* from
  # the repository's root, once per gem as Rake loads the Rakefile, which
  # walks the shared target/ and the bundle too; on Windows that took
  # seconds a walk and a minute a load. Its ext_dir/** patterns name
  # ext/<crate> at the root, where nothing is.
  def source_files
    list = FileList[*source_patterns]
    list.exclude(File.join(target_directory, "**/*"))
    list
  end

  # The globs of #source_files.
  def source_patterns
    [
      "#{@ferro_gem.dir}/ext/**/*.{rs,rb,c,h,toml,txt}",
      "#{@ferro_gem.dir}/**/Cargo.{toml,lock}",
      "#{@ferro_gem.dir}/vendor/**/*.rs",
      "#{@ferro_gem.dir}/**/.cargo/**/*",
    ]
  end

  # rb_sys's rb_sys:env:default task sets RB_SYS_CARGO_MANIFEST_DIR in the
  # environment, once per rake run, with ||= (rb_sys 0.9.130
  # extensiontask.rb:106-110). Every extension task shares that task, so
  # with two gems the first gem's crate wins, and since each Makefile
  # assigns the variable with ?=, the environment overrides the second
  # gem's own and make builds the first gem's crate twice. Each Makefile
  # already names its own crate (rb_sys mkmf.rb:77), so this task leaves
  # the variable unset.
  def define_env_tasks
    super
    Rake::Task["rb_sys:env:default"].clear_actions
    task "rb_sys:env:default" do
      ENV["RB_SYS_CARGO_TARGET_DIR"] ||= target_directory
      ENV["RB_SYS_CARGO_PROFILE"] ||= "release"
    end
  end

  # Every build copies what Cargo leaves in the target folder to the
  # extension in the build folder, by removing the extension an earlier
  # build left there. rb_sys's Makefile alone copies only a library newer
  # than the extension (rb_sys 0.9.130, mkmf.rb). Cargo puts a build it
  # compiled before back with its old time, as when a checkout moves to a
  # lockfile it has built with, and the extension kept then imports symbols
  # that the libraries copied beside it don't export (#571).
  #
  # compile:assume:<gem>, which a rake runs once the gem's extension is
  # compiled at the commit it checks, by itself or by the rake that started
  # it, and which leaves every later compile of the gem in that rake
  # nothing to do (docs/contributors/design/gate.md, "Checks that run beside
  # the others"). Without it each rake that compiles the gem runs its
  # extconf.rb, make, and make install again, since the rb_sys:env:default
  # task every Makefile depends on is a task, not a file, and so always
  # newer than the Makefile; and make install writes the extension into
  # the gem's lib while a test process beside it may have it loaded. It
  # empties compile:<extension>:<platform>, which both compile:<gem> and
  # rake-compiler's compile reach, and crates:<gem>, since the compile it
  # assumes wrote the gem's crates.
  def define_compile_tasks(for_platform = nil, ruby_ver = RUBY_VERSION)
    super
    return if for_platform

    # A compile writes the crates after Rake has listed these files, and a
    # write can remove one, as for a release of a crate that deletes a file.
    # A file task of its own has Rake count a removed file as a change,
    # where it would otherwise stop for want of a way to build it.
    source_files.grep(%r{/(?:vendor|ext/ferro_\w+_dylib)/}).each { |path| file path }

    built = "#{tmp_dir}/#{platform}/#{@name}/#{ruby_ver}/#{binary(platform)}"
    remove = task("compile:remove:#{@ferro_gem.short_name}") { rm_f built }
    file built => remove.name

    # extconf.rb writes into the Makefile the rustc arguments ferro-std's
    # toolchain gives, and the rule that installs the license notices, so a
    # change to ferro-std's build code configures the gem again.
    file "#{tmp_dir}/#{platform}/#{@name}/#{ruby_ver}/Makefile" => FileList["gems/std/ext/ferro_std/*.rb"]

    compile = "compile:#{@name}:#{platform}"
    task "compile:assume:#{@ferro_gem.short_name}" do
      Rake::Task[compile].clear_prerequisites.clear_actions
      Rake::Task["crates:#{@ferro_gem.short_name}"].clear
    end
  end

  # The warnings that the commands of the compiles in this rake have printed
  # (CargoOutput), for a strict compile to fail on.
  WARNINGS = Thread::Queue.new

  # make, with this Ruby's path in RUBY as the gems' tests give it when they
  # compile a fixture. mkmf's Makefile spells the path another way on Windows,
  # and Cargo compiles rb-sys again when RUBY differs from the last build
  # (FixtureBuilds).
  private def make
    "#{super} RUBY=#{RbConfig.ruby.shellescape}"
  end

  # A strict compile runs the tasks of several gems at once (compile_strictly,
  # tasks/compile.rake), where rake-compiler's change the folder of the whole
  # process and let a command print as it goes. So a change of folder is this
  # thread's alone, for the commands it runs, and what a command prints comes
  # out whole once it ends, with each warning at the start of a line, where
  # CargoOutput looks.
  private def chdir(folder)
    Thread.current[:ferro_folder] = folder
    yield
  ensure
    Thread.current[:ferro_folder] = nil
  end

  private def sh(*command, chdir: Thread.current[:ferro_folder] || Dir.pwd)
    printed = StringIO.new
    command = command.first.shellsplit if command.one?
    output = CargoOutput.run(*command, chdir:, out: printed)
    CargoOutput.warnings(output).each { |warning| WARNINGS << "#{@ferro_gem.name}: #{warning}" }
  ensure
    $stdout.print(printed.string)
  end
end
