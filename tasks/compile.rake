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
FERRO_GEMS.each do |gem|
  extension = FerroExtensionTask.new(gem) do |ext|
    ext.lib_dir = gem.extension_dir
    ext.tmp_dir = gem.build_tmp_dir
    ext.config_options += gem.test_hooks_config + gem.chosen_options
  end
  # A compile asks for extconf.rb before the Makefile and the sources, so
  # the crates are in place before extconf.rb or make reads them (Rakefile).
  task extension.extconf => "crates:#{gem.short_name}"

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
