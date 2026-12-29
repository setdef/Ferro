# frozen_string_literal: true

require_relative "ferro_extension_task"

# One extension task per gem. rake-compiler names them after the
# extension (compile:ferro_arboard); compile:<gem> is the short name.
#
# A gem with test hooks gets <tt>--enable-test-hooks</tt> for its extconf.rb,
# so every development and test compile builds them (FerroGem#test_hooks).
# The option set FERRO_OPTIONS chooses for a gem reaches its extconf.rb
# the same way, as an installer's arguments after <tt>--</tt> do, and it
# configures in a folder of its own (FerroGem#build_tmp_dir).
#
# A gem whose crate this platform's Ferro gems don't use has no extension to
# compile here (FerroGem#built_on?), so compiling it compiles the gems it
# needs and writes the library crates its tests build against, and
# compile:assume:<gem> takes those as written.
FERRO_GEMS.each do |gem|
  unless gem.built_on?
    desc "Compile the gems #{gem.name} needs, since it has no extension on this platform"
    task "compile:#{gem.short_name}" => ["crates:#{gem.short_name}", *gem.needs.map { |need| "compile:#{need}" }]
    task("compile:assume:#{gem.short_name}") { Rake::Task["crates:#{gem.short_name}"].clear }
    next
  end

  extension = FerroExtensionTask.new(gem) do |ext|
    ext.lib_dir = gem.extension_dir
    ext.tmp_dir = gem.build_tmp_dir
    ext.config_options += gem.test_hooks_config + gem.chosen_options
  end
  # A compile asks for extconf.rb before the Makefile and the sources, so
  # the crates are in place before extconf.rb or make reads them (Rakefile).
  task extension.extconf => "crates:#{gem.short_name}"

  # The gems it needs come first, since its extconf.rb may read the record of
  # the features that a needed gem's library was built with, which that gem's
  # compile writes (gems/std/docs/contributors/design.md, "The features a
  # library was built with").
  desc "Compile #{gem.name}'s native extension"
  task "compile:#{gem.short_name}" => [*gem.needs.map { |need| "compile:#{need}" }, "compile:#{gem.extension_name}"]
end

require_relative "cargo_output"

# Runs +tasks+, each compile or compile:<gem>, in one child rake, and aborts
# on any warning in its output (CargoOutput), since rake-compiler runs make,
# and rb_sys's Makefile runs cargo, without looking at what either prints.
# One rake runs each extension's compile once, where a rake for each gem
# would run it again for every gem that needs it.
def compile_strictly(*tasks)
  CargoOutput.run!(Gem.ruby, "-S", "rake", *tasks)
rescue CargoOutput::Failure => e
  abort "❌ #{e.message}"
end

# The gate starts here; later compiles are no-ops.
desc "Compile every gem's extension, failing on any rustc or Cargo warning"
task "compile:strict" do
  compile_strictly("compile")
end

namespace :compile do
  namespace :strict do
    FERRO_GEMS.each do |gem|
      desc "Compile #{gem.name}'s extension, failing on any rustc or Cargo warning"
      task gem.short_name do
        compile_strictly("compile:#{gem.short_name}")
      end
    end
  end
end
