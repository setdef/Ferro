# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#++

require_relative "tasks/ferro_gems"

# One target per gem, so each gem's signatures check its own code, with the
# standard libraries its signatures name (FerroGem#rbs_libraries), the same
# list rbs:validate loads. The signature files of the other side of each
# feature, as the build FERRO_OPTIONS chooses it, are left out
# (FerroGem#feature_sigs), and so is the code they describe, which such a
# build never loads (FerroGem#absent_code).
FERRO_GEMS.each do |ferro_gem|
  target ferro_gem.short_name.to_sym do
    signature File.join(ferro_gem.dir, "sig")
    ignore_signature(*ferro_gem.absent_sigs)
    check File.join(ferro_gem.dir, "lib")
    ignore(*ferro_gem.absent_code)
    library(*ferro_gem.rbs_libraries) unless ferro_gem.rbs_libraries.empty?
  end
end
