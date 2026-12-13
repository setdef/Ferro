# frozen_string_literal: true

require "rb_sys/extensiontask"

# rb_sys's extension task for a gem under gems/.
#
# rb_sys finds the crate by running cargo metadata in the working directory.
# Rake runs at the repository root, and each gem is its own Cargo workspace
# (docs/contributors/design/repository.md), so this task asks Cargo from
# inside the gem. Every other path stays relative to the root. It takes no
# gemspec: rake-compiler would stage the gemspec's files, which are relative
# to the gem, for native gems Ferro does not build.
class FerroExtensionTask < RbSys::ExtensionTask
  # [gem] The FerroGem to compile.
  def initialize(gem, &)
    @ferro_gem = gem
    super(gem.extension_name, &)
  end

  # The crate's metadata, read from the gem's own workspace.
  def cargo_metadata
    @cargo_metadata ||= Dir.chdir(@ferro_gem.dir) { RbSys::Cargo::Metadata.new(@name).load! }
  end

  # The files a rebuild depends on: the gem's crates, the extension's and
  # any other in its ext folder, as ferro-runtime's shared library is, with
  # the files their build scripts read, its Cargo and .cargo files, vendored
  # ones included, the vendored crates' sources (the patched magnus is
  # compiled into the extension), and nothing of another gem.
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
  # rake-compiler's compile reach.
  def define_compile_tasks(for_platform = nil, ruby_ver = RUBY_VERSION)
    super
    return if for_platform

    compile = "compile:#{@name}:#{platform}"
    task "compile:assume:#{@ferro_gem.short_name}" do
      Rake::Task[compile].clear_prerequisites.clear_actions
    end
  end
end

# One extension task per gem. rake-compiler names them after the
# extension (compile:ferro_arboard); compile:<gem> is the short name.
#
# A gem with test hooks gets <tt>--enable-test-hooks</tt> for its extconf.rb,
# so every development and test compile builds them (FerroGem#test_hooks).
# The option set FERRO_OPTIONS chooses for a gem reaches its extconf.rb
# the same way, as an installer's arguments after <tt>--</tt> do, and it
# configures in a folder of its own (FerroGem#build_tmp_dir).
FERRO_GEMS.each do |gem|
  FerroExtensionTask.new(gem) do |ext|
    ext.lib_dir = gem.extension_dir
    ext.tmp_dir = gem.build_tmp_dir
    ext.config_options += gem.test_hooks_config + gem.chosen_options
  end

  desc "Compile #{gem.name}'s native extension"
  task "compile:#{gem.short_name}" => ["compile:#{gem.extension_name}", *gem.needs.map { |need| "compile:#{need}" }]
end

require_relative "cargo_output"

# rake-compiler runs make, and rb_sys's Makefile runs cargo, without
# looking at what either prints, so this compiles in a child rake and fails
# on any warning in its output (CargoOutput). The gate starts here; later
# compiles are no-ops.
desc "Compile every gem's extension, failing on any rustc or Cargo warning"
task "compile:strict" do
  CargoOutput.run!(Gem.ruby, "-S", "rake", "compile")
rescue CargoOutput::Failure => e
  abort "❌ #{e.message}"
end

namespace :compile do
  namespace :strict do
    FERRO_GEMS.each do |gem|
      desc "Compile #{gem.name}'s extension, failing on any rustc or Cargo warning"
      task gem.short_name do
        CargoOutput.run!(Gem.ruby, "-S", "rake", "compile:#{gem.short_name}")
      rescue CargoOutput::Failure => e
        abort "❌ #{e.message}"
      end
    end
  end
end
