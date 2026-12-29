# frozen_string_literal: true

require_relative "tasks/ferro_gems"

# One target per gem, so each gem's signatures check its own code, with the
# signatures of the gems it needs, whose types its own name, and the
# standard libraries all of them name (FerroGem#with_needed,
# FerroGem#sig_libraries), what rbs:validate loads. The signature files of
# the other side of each feature, as the build FERRO_OPTIONS chooses it,
# are left out (FerroGem#feature_sigs), and so is the code they describe,
# which such a build never loads (FerroGem#absent_code).
# Each Steep worker loads the signatures of every target for each target as
# it starts, so one gem's task (tasks/rbs.rake) sets FERRO_STEEP_GEM, and
# then that gem's target is the only one. The gems it needs are a group of
# that target, which Steep reads and doesn't check, since a signature file
# is of the first group or target that takes it, and the task asks for the
# target's files alone.
only = ENV.fetch("FERRO_STEEP_GEM", nil)
checked = only ? [FERRO_GEMS.to_h { |gem| [gem.short_name, gem] }.fetch(only)] : FERRO_GEMS

checked.each do |ferro_gem|
  needed = ferro_gem.with_needed - [ferro_gem]

  target ferro_gem.short_name.to_sym do
    own = only ? [ferro_gem] : ferro_gem.with_needed
    own.each do |read|
      signature File.join(read.dir, "sig")
      ignore_signature(*read.absent_sigs)
    end
    check File.join(ferro_gem.dir, "lib")
    ignore(*ferro_gem.absent_code)
    library(*ferro_gem.sig_libraries) unless ferro_gem.sig_libraries.empty?

    if only && needed.any?
      group :needed do
        needed.each do |read|
          signature File.join(read.dir, "sig")
          ignore_signature(*read.absent_sigs)
        end
      end
    end
  end
end
