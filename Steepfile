# frozen_string_literal: true

require_relative "tasks/ferro_gems"

# One target per gem, so each gem's signatures check its own code, with the
# signatures of the gems it needs, whose types its own name, and the
# standard libraries all of them name (FerroGem#with_needed,
# FerroGem#sig_libraries), what rbs:validate loads. The signature files of
# the other side of each feature, as the build FERRO_OPTIONS chooses it,
# are left out (FerroGem#feature_sigs), and so is the code they describe,
# which such a build never loads (FerroGem#absent_code).
# Each Steep worker loads the signatures of every target as it starts, so
# one gem's task (tasks/rbs.rake) sets FERRO_STEEP_GEM, and then only that
# gem and the gems it needs get targets. The needed gems' targets stay so
# that their signature files stay theirs: a gem's own target would
# otherwise take them and check them.
only = ENV.fetch("FERRO_STEEP_GEM", nil)
checked = only ? FERRO_GEMS.to_h { |gem| [gem.short_name, gem] }.fetch(only).with_needed : FERRO_GEMS

FERRO_GEMS.each do |ferro_gem|
  next unless checked.include?(ferro_gem)

  target ferro_gem.short_name.to_sym do
    ferro_gem.with_needed.each do |read|
      signature File.join(read.dir, "sig")
      ignore_signature(*read.absent_sigs)
    end
    check File.join(ferro_gem.dir, "lib")
    ignore(*ferro_gem.absent_code)
    library(*ferro_gem.sig_libraries) unless ferro_gem.sig_libraries.empty?
  end
end
