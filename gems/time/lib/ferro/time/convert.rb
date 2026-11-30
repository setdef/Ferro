# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

module Ferro
  module Time
    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: MIT OR Apache-2.0
    # SPDX-SnippetCopyrightText: Jacob Pratt et al.
    # SPDX-SnippetComment: the convert module and its deprecation note from
    #   time 0.3.55 src/lib.rs:94-98
    #++

    module Convert
      Nanosecond = Ferro::Time::Unit::Nanosecond

      Microsecond = Ferro::Time::Unit::Microsecond

      Millisecond = Ferro::Time::Unit::Millisecond

      Second = Ferro::Time::Unit::Second

      Minute = Ferro::Time::Unit::Minute

      Hour = Ferro::Time::Unit::Hour

      Day = Ferro::Time::Unit::Day

      Week = Ferro::Time::Unit::Week

      Unit = Ferro::Time::Unit::Unit
    end

    deprecate_constant :Convert

    #--
    # SPDX-SnippetEnd
    #++
  end
end
