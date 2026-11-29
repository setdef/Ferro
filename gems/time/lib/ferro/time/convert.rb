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

    # Deprecated module for units of time.
    #
    # Deprecated: "import from +time::unit+ instead". Use Unit, whose
    # values these are.
    #
    # time kept its units under this name before it moved them to +unit+,
    # and re-exports every one of them here, so <tt>Convert::Second</tt>
    # is the same value as <tt>Unit::Second</tt>, and Convert::Unit is
    # Unit::Unit. Naming +Convert+ warns when Ruby's deprecation warnings
    # are on (<tt>ruby -W:deprecated</tt>), as Rust warns at a +use+ of a
    # deprecated item.
    #
    # Mirrors time's deprecated +convert+ module (<tt>src/lib.rs:94-98</tt>),
    # <tt>pub use time_core::unit::*</tt>.
    #
    # === Example
    #
    #   Ferro::Time::Convert::Nanosecond.per(Ferro::Time::Convert::Second) # => 1_000_000_000
    #   Ferro::Time::Convert::Second.equal?(Ferro::Time::Unit::Second) # => true
    module Convert
      # Unit::Nanosecond.
      Nanosecond = Ferro::Time::Unit::Nanosecond

      # Unit::Microsecond.
      Microsecond = Ferro::Time::Unit::Microsecond

      # Unit::Millisecond.
      Millisecond = Ferro::Time::Unit::Millisecond

      # Unit::Second.
      Second = Ferro::Time::Unit::Second

      # Unit::Minute.
      Minute = Ferro::Time::Unit::Minute

      # Unit::Hour.
      Hour = Ferro::Time::Unit::Hour

      # Unit::Day.
      Day = Ferro::Time::Unit::Day

      # Unit::Week.
      Week = Ferro::Time::Unit::Week

      # Unit::Unit, the enum of the units.
      Unit = Ferro::Time::Unit::Unit
    end

    deprecate_constant :Convert

    #--
    # SPDX-SnippetEnd
    #++
  end
end
