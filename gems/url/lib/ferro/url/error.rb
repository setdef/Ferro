# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

module Ferro
  module Url
    # A call the url crate refused without saying why.
    #
    # Many of the crate's setters and conversions answer only yes or no.
    # Url#set_port cannot set a port on a <tt>mailto:</tt> URL,
    # Url#set_scheme cannot turn +http+ into +foo+, Url.from_file_path
    # cannot take a relative path. Each such method raises this class when
    # the crate says no, and returns +nil+ or its result when it says yes,
    # so a refusal never passes in silence.
    #
    # The message says which of the crate's functions refused, as in
    # <tt>url::Url::set_port returned Err(())</tt>. In Rust these functions
    # return <tt>Result<_, ()></tt>, a result or an error that holds
    # nothing, and Rust's compiler warns a caller who ignores it; the crate has no error
    # type for them, so ferro-url adds this one. ParseError, the crate's
    # error type for text that does not parse, is not a subclass: rescue it
    # separately ({Exceptions}[rdoc-ref:Ferro::Url@Exceptions]).
    #
    # A panic inside the crate (Rust's crash on a bug), which would
    # otherwise end the Ruby process, raises this class too, with the
    # message <tt>url panicked: ...</tt>. On the inputs the crate is
    # known to panic on, the gem raises Ruby's classes with Rust's message
    # before the crate runs: +RangeError+ for a slice of a URL that runs
    # backward, +ArgumentError+ for a FormUrlencoded::Serializer start
    # position the crate cannot use, and +IOError+ for a serializer used
    # after +finish+, as for a closed IO.
    #
    # === Examples
    #
    #   url = Ferro::Url::Url.parse("mailto:rms@example.net")
    #   begin
    #     url.set_port(80)
    #   rescue Ferro::Url::Error => e
    #     e.message # => "url::Url::set_port returned Err(())"
    #   end
    class Error < StandardError
    end
  end
end
