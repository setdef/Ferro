# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#++

# What RDoc 8.1 reads of a gem, as RubyGems has it read the gem when it
# builds the gem's ri and HTML pages: the files the gemspec gives it, with
# its options (docs/contributors/design/gate.md, "Doc comments in sig/").
module GemRDoc
  # The RDoc store for the gem in +dir+, parsed from the gemspec's
  # +require_paths+ and +extra_rdoc_files+ with its +rdoc_options+, and
  # completed, so it holds what RDoc publishes. Raises RuntimeError on an
  # RDoc older than 8.1, which reads no signatures.
  def self.store(dir)
    require "rdoc"
    raise "RDoc #{RDoc::VERSION} cannot read signatures; the check needs RDoc 8.1 or later" if Gem::Version.new(RDoc::VERSION) < Gem::Version.new("8.1")

    Dir.chdir(dir) do
      spec = Gem::Specification.load(Dir.glob("*.gemspec").first)
      options = RDoc::Options.new
      options.parse([*spec.rdoc_options, "--quiet", *spec.require_paths, *spec.extra_rdoc_files])
      options.finish
      store = RDoc::Store.new(options)
      rdoc = RDoc::RDoc.new
      rdoc.options = options
      rdoc.store = store
      # parse_files counts each file in the statistics RDoc#document sets
      # up, and RDoc offers no other way to give it them.
      rdoc.instance_variable_set(:@stats, RDoc::Stats.new(store, 0, options.verbosity))
      rdoc.parse_files(options.files)
      store.complete(options.visibility)
      store
    end
  end
end
