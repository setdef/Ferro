// SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! `Url`, `ParseOptions`, `PathSegmentsMut`, and slicing (url 2.5.9
//! `src/lib.rs`, `src/path_segments.rs`, `src/slicing.rs`).

use std::borrow::Cow;
use std::cell::RefCell;
use std::net::{IpAddr, Ipv4Addr, Ipv6Addr, SocketAddr};
use std::path::PathBuf;
#[cfg(feature = "test-hooks")]
use std::sync::Condvar;
use std::sync::{Mutex, MutexGuard, OnceLock, PoisonError};

use magnus::{
    function, prelude::*, typed_data::Obj, Error, RArray, RModule, RString, Ruby, Symbol, Value,
};
use url::{Position, Url};

use crate::copy::Copied;
use crate::form::{self, Encodings};
use crate::gvl;
use crate::iter::{self, NativeParse};
use crate::values::{host_to_ruby, origin_to_ruby, parse_error, syntax_violation_name};
use crate::{capture, cloned, guarded, Failure, Panic};

/// The Ruby `Ferro::Url::Native::Url`, which `Ferro::Url::Url` holds.
///
/// url's `Url` is `Send` and `Sync`, and a Ruby object may be reached from
/// several threads, so it sits behind a `Mutex`. The lock is held only around
/// url's own work, which touches nothing of Ruby's: no call, no allocation,
/// no class lookup (`docs/contributors/design/gems/url.md`,
/// "Nothing of Ruby's under a Url's lock"). `read` and `mutate` return Rust
/// values and a `Failure`, and callers build Ruby values once the lock is
/// released.
#[magnus::wrap(
    class = "Ferro::Url::Native::Url",
    free_immediately,
    size,
    frozen_shareable
)]
pub struct NativeUrl(Mutex<Url>);

impl NativeUrl {
    pub const fn new(url: Url) -> Self {
        Self(Mutex::new(url))
    }

    /// The `Url`, recovering a lock a panic poisoned: `mutate` restores the
    /// value a panic interrupted before the lock is released, so the value
    /// is always whole.
    pub fn lock(&self) -> MutexGuard<'_, Url> {
        self.0.lock().unwrap_or_else(PoisonError::into_inner)
    }

    /// A copy of the `Url`, as its `Clone` (`src/lib.rs:225`) makes one,
    /// or the panic that raised.
    pub fn snapshot(&self) -> Result<Url, Panic> {
        cloned(&*self.lock())
    }

    /// Runs `read` on the `Url` under `catch_unwind`, with the lock held
    /// only for the call. `read` touches nothing of Ruby's.
    pub fn read<T>(&self, read: impl FnOnce(&Url) -> T) -> Result<T, Failure> {
        let url = self.lock();
        capture(|| read(&url)).map_err(Failure::Panic)
    }

    /// Runs `change` on the `Url` under `catch_unwind`, with the lock held
    /// only for the call. If url panics, the `Url` is put back as it was, so
    /// no broken offsets survive (`docs/contributors/design/gems/url.md`,
    /// "Url is an entity"). `change` touches nothing of Ruby's.
    pub fn mutate<T>(
        &self,
        change: impl FnOnce(&mut Url) -> Result<T, Failure>,
    ) -> Result<T, Failure> {
        let mut url = self.lock();
        change_or_restore(&mut url, change).unwrap_or_else(|panic| Err(Failure::Panic(panic)))
    }

    /// Runs `change`, a `PathSegmentsMut` or `Serializer` operation that
    /// lengthens the serialization by at most `growth` bytes, as `mutate`
    /// does, but copies the `Url` first only when the result could reach
    /// `LONGEST` (`change_within`).
    pub fn grow<T>(
        &self,
        growth: usize,
        change: impl FnOnce(&mut Url) -> Result<T, Failure>,
    ) -> Result<T, Failure> {
        let mut url = self.lock();
        change_within(&mut url, growth, change).unwrap_or_else(|panic| Err(Failure::Panic(panic)))
    }
}

/// The `Url` that `placeholder` copies, parsed once by `prepare`.
static PLACEHOLDER: OnceLock<Url> = OnceLock::new();

/// How many times `parse_placeholder` has run, which the test
/// `an_allocator_makes_no_crate_parse` reads.
#[cfg(test)]
static PARSES: std::sync::atomic::AtomicUsize = std::sync::atomic::AtomicUsize::new(0);

/// `about:blank`, parsed under `catch_unwind`.
fn parse_placeholder() -> Result<Url, Panic> {
    #[cfg(test)]
    PARSES.fetch_add(1, std::sync::atomic::Ordering::SeqCst);
    capture(|| Url::parse("about:blank"))?
        .map_err(|error| Panic(format!("about:blank is not a URL: {error}")))
}

/// Parses the `placeholder` once, as the extension is initialized, so that
/// no allocator calls into url
/// (`docs/contributors/design/gems/url.md`, "Ractors").
pub fn prepare() -> Result<(), Panic> {
    if PLACEHOLDER.get().is_none() {
        // A second thread that gets here first has set the same value.
        let _ = PLACEHOLDER.set(parse_placeholder()?);
    }
    Ok(())
}

/// A `Url` Ruby 4.1 allocates before it loads the copy it makes of another
/// Ractor's `Url` into it (`copy.rs`): a clone of `about:blank`, which
/// `prepare` parsed. Ruby's own code never makes one: the functions here do.
///
/// # Panics
///
/// If `prepare` has not run, which `init` does before it defines a class.
pub fn placeholder() -> Url {
    PLACEHOLDER
        .get()
        .expect("`prepare` ran as the extension was initialized")
        .clone()
}

impl Default for NativeUrl {
    fn default() -> Self {
        Self::new(placeholder())
    }
}

impl Copied for NativeUrl {
    type Value = Url;

    fn dump(&self) -> Result<Url, Failure> {
        self.read(Url::clone)
    }

    fn load(&self, value: Url) {
        *self.lock() = value;
    }
}

/// The native URL `url` wraps, or `FrozenError` if `url` is frozen, through
/// magnus 0.9.4's `check_frozen` (`value.rs:1064-1072`), which works like
/// Ruby's `rb_check_frozen` but sets no `FrozenError#receiver`. A frozen
/// `Ferro::Url::Url` freezes its native URL, so this refuses a change however
/// the native URL is reached (`docs/contributors/design/gems/url.md`,
/// "Url is an entity").
pub fn writable(url: &Obj<NativeUrl>) -> Result<&NativeUrl, Error> {
    url.check_frozen()?;
    Ok(url)
}

/// `Err(())` as a `Failure` naming `function`
/// (`docs/contributors/design/gems/url.md`, "Error, for `Result<_, ()>`").
pub const fn unit(result: Result<(), ()>, function: &'static str) -> Result<(), Failure> {
    match result {
        Ok(()) => Ok(()),
        Err(()) => Err(Failure::Unit(function)),
    }
}

/// `ArgumentError` for a name the Ruby side never sends.
fn unknown(ruby: &Ruby, what: &str, name: &str) -> Error {
    Error::new(ruby.exception_arg_error(), format!("no {what} {name}"))
}

/// Runs `change` on `url` under `catch_unwind`, putting `url` back as it
/// was before when `change` panics, or leaves a serialization longer than
/// `u32::MAX`, which raises as the `Overflow` url's `to_u32(..).unwrap()`
/// panics with.
///
/// url keeps each offset as a `u32`, and some changes (`restore_after_path`,
/// `src/lib.rs:1803-1817`, and the like) move offsets with plain `u32`
/// arithmetic after checking only one length, so a release build wraps
/// them past 4 GiB with no panic. Every offset is at most the
/// serialization's length, so a serialization within `u32::MAX` holds none
/// that wrapped, and this check is exact
/// (`docs/contributors/design/gems/url.md`, "Url is an entity").
fn change_or_restore<T>(url: &mut Url, change: impl FnOnce(&mut Url) -> T) -> Result<T, Panic> {
    let before = cloned(&*url)?;
    let outcome = capture(|| change(url));
    if outcome.is_err() {
        *url = before;
        return outcome;
    }
    if url.as_str().len() > u32::MAX as usize {
        *url = before;
        return Err(Panic::overflow());
    }
    outcome
}

/// The longest serialization a `PathSegmentsMut` or `Serializer` operation
/// can leave without a panic: url converts its offsets to `u32` through
/// `to_u32(..).unwrap()` (`src/parser.rs:1751-1757`), and a `String` whose
/// capacity would double past `isize::MAX` panics, which only a 32-bit
/// system reaches first. `usize::MAX / 4` is `isize::MAX / 2`.
const LONGEST: usize = {
    let offsets = u32::MAX as usize;
    let capacity = usize::MAX / 4;
    if offsets < capacity {
        offsets
    } else {
        capacity
    }
};

/// Runs `change` on `url` under `catch_unwind`, as `change_or_restore`
/// does, with the copy taken only when `url`'s length and `growth`, the most
/// `change` can add to it, come to more than `LONGEST`.
///
/// A `PathSegmentsMut` or `Serializer` operation can panic only where url
/// converts a length to `u32` (`src/lib.rs:1610`, `:1709`, `:1804`;
/// `src/path_segments.rs:52`) and where a `String` grows, and none of those
/// lengths passes the `Url`'s length before the change plus `growth`. So an
/// operation within `LONGEST` cannot panic, and needs no copy to put back
/// (`docs/contributors/design/gems/url.md`, "Url is an entity", gives the
/// rest of the proof).
fn change_within<T>(
    url: &mut Url,
    growth: usize,
    change: impl FnOnce(&mut Url) -> T,
) -> Result<T, Panic> {
    if url.as_str().len().saturating_add(growth) <= LONGEST {
        capture(|| change(url))
    } else {
        change_or_restore(url, change)
    }
}

/// `Url::parse(input)` (`src/lib.rs:318-342`).
fn url_parse(ruby: &Ruby, input: String) -> Result<NativeUrl, Error> {
    guarded(ruby, move || {
        Url::parse(&input)
            .map(NativeUrl::new)
            .map_err(|error| parse_error(ruby, error))
    })
}

/// The first exception a Ruby callback raised during a parse, kept so the
/// callback can answer url and the exception be raised once url returns.
struct Failures(RefCell<Option<Error>>);

impl Failures {
    const fn new() -> Self {
        Self(RefCell::new(None))
    }

    fn failed(&self) -> bool {
        self.0.borrow().is_some()
    }

    fn keep(&self, failure: Error) {
        self.0.borrow_mut().get_or_insert(failure);
    }

    fn finish(self) -> Result<(), Error> {
        self.0.into_inner().map_or(Ok(()), Err)
    }
}

/// `ParseOptions::parse(input)` (`src/lib.rs:304-314`) with the options a
/// Ruby `ParseOptions` holds: a copy of the base URL, and the Ruby callables
/// for the encoding override and the syntax violations, which the Ruby side
/// wraps to take and return plain values
/// (`docs/contributors/design/gems/url.md`, "`ParseOptions` and callbacks").
fn url_options_parse(
    ruby: &Ruby,
    input: String,
    base: Option<&NativeUrl>,
    encoding: Option<Value>,
    violation: Option<Value>,
) -> Result<NativeUrl, Error> {
    let base = base
        .map(NativeUrl::snapshot)
        .transpose()
        .map_err(|panic| panic.into_error(ruby))?;
    let failures = Failures::new();
    let parsed = {
        let encode = form::encoder(|text| {
            let fallback = || Cow::Owned(text.as_bytes().to_vec());
            match encoding {
                Some(callable) if !failures.failed() => {
                    match callable.funcall::<_, _, RString>("call", (text,)) {
                        Ok(bytes) => Cow::Owned(bytes.to_bytes().to_vec()),
                        Err(failure) => {
                            failures.keep(failure);
                            fallback()
                        }
                    }
                }
                _ => fallback(),
            }
        });
        let report = |found: url::SyntaxViolation| {
            let Some(callable) = violation else { return };
            if failures.failed() {
                return;
            }
            let called = syntax_violation_name(found)
                .and_then(|name| capture(|| (name, found.description().to_owned(), found as u8)))
                .map_err(|panic| panic.into_error(ruby))
                .and_then(|text| callable.funcall::<_, _, Value>("call", text));
            if let Err(failure) = called {
                failures.keep(failure);
            }
        };
        guarded(ruby, move || {
            let encode: &dyn Fn(&str) -> Cow<'_, [u8]> = &encode;
            let report: &dyn Fn(url::SyntaxViolation) = &report;
            Ok(Url::options()
                .base_url(base.as_ref())
                .encoding_override(encoding.map(|_| encode))
                .syntax_violation_callback(violation.map(|_| report))
                .parse(&input))
        })?
    };
    failures.finish()?;
    parsed
        .map(NativeUrl::new)
        .map_err(|error| parse_error(ruby, error))
}

/// `join(input)` (`src/lib.rs:412-472`).
fn url_join(ruby: &Ruby, url: &NativeUrl, input: String) -> Result<NativeUrl, Error> {
    url.read(move |url| url.join(&input))
        .and_then(|joined| joined.map_err(Failure::Parse))
        .map(NativeUrl::new)
        .map_err(|failure| failure.into_error(ruby))
}

/// `make_relative(other)` (`src/lib.rs:474-604`). `other` is copied first,
/// since it may be the same `Url`, whose lock is held.
fn url_make_relative(
    ruby: &Ruby,
    url: &NativeUrl,
    other: &NativeUrl,
) -> Result<Option<String>, Error> {
    let other = other.snapshot().map_err(|panic| panic.into_error(ruby))?;
    url.read(|url| url.make_relative(&other))
        .map_err(|failure| failure.into_error(ruby))
}

/// `Clone` (`src/lib.rs:226`).
fn url_clone(ruby: &Ruby, url: &NativeUrl) -> Result<NativeUrl, Error> {
    url.read(|url| NativeUrl::new(url.clone()))
        .map_err(|failure| failure.into_error(ruby))
}

/// `as_str` (`src/lib.rs:633-654`), which `Display`, `From<Url> for String`,
/// `AsRef<str>`, and `quirks::href` also return.
fn url_as_str(ruby: &Ruby, url: &NativeUrl) -> Result<String, Error> {
    url.read(|url| url.as_str().to_owned())
        .map_err(|failure| failure.into_error(ruby))
}

/// `Debug` (`src/lib.rs:2808-2825`), formatted by Rust.
fn url_debug(ruby: &Ruby, url: &NativeUrl) -> Result<String, Error> {
    url.read(|url| format!("{url:?}"))
        .map_err(|failure| failure.into_error(ruby))
}

/// `origin` (`src/lib.rs:810-884`).
fn url_origin(ruby: &Ruby, url: &NativeUrl) -> Result<RArray, Error> {
    let origin = url
        .read(Url::origin)
        .map_err(|failure| failure.into_error(ruby))?;
    Ok(origin_to_ruby(ruby, origin))
}

/// One of the getters that return a `&str`, by name.
fn url_str(ruby: &Ruby, url: &NativeUrl, name: Symbol) -> Result<String, Error> {
    let name = name.name()?;
    url.read(|url| {
        match name.as_ref() {
            "scheme" => Some(url.scheme()),
            "authority" => Some(url.authority()),
            "username" => Some(url.username()),
            "path" => Some(url.path()),
            _ => None,
        }
        .map(str::to_owned)
    })
    .map_err(|failure| failure.into_error(ruby))?
    .ok_or_else(|| unknown(ruby, "Url getter", &name))
}

/// One of the getters that return an `Option<&str>`, by name.
fn url_option_str(ruby: &Ruby, url: &NativeUrl, name: Symbol) -> Result<Option<String>, Error> {
    let name = name.name()?;
    url.read(|url| {
        match name.as_ref() {
            "password" => Ok(url.password()),
            "host_str" => Ok(url.host_str()),
            "domain" => Ok(url.domain()),
            "query" => Ok(url.query()),
            "fragment" => Ok(url.fragment()),
            _ => Err(()),
        }
        .map(|text| text.map(str::to_owned))
    })
    .map_err(|failure| failure.into_error(ruby))?
    .map_err(|()| unknown(ruby, "Url getter", &name))
}

/// One of the getters that return a `bool`, by name.
fn url_bool(ruby: &Ruby, url: &NativeUrl, name: Symbol) -> Result<bool, Error> {
    let name = name.name()?;
    url.read(|url| match name.as_ref() {
        "is_special" => Ok(url.is_special()),
        "has_authority" => Ok(url.has_authority()),
        "cannot_be_a_base" => Ok(url.cannot_be_a_base()),
        "has_host" => Ok(url.has_host()),
        _ => Err(()),
    })
    .map_err(|failure| failure.into_error(ruby))?
    .map_err(|()| unknown(ruby, "Url getter", &name))
}

/// `port` and `port_or_known_default` (`src/lib.rs:1243-1302`).
fn url_port(ruby: &Ruby, url: &NativeUrl, or_known_default: bool) -> Result<Option<u16>, Error> {
    url.read(|url| {
        if or_known_default {
            url.port_or_known_default()
        } else {
            url.port()
        }
    })
    .map_err(|failure| failure.into_error(ruby))
}

/// `host` (`src/lib.rs:1169-1207`), copied out under the lock and turned
/// into Ruby values after it.
fn url_host(ruby: &Ruby, url: &NativeUrl) -> Result<Option<RArray>, Error> {
    let host = url
        .read(|url| url.host().map(|host| host.to_owned()))
        .map_err(|failure| failure.into_error(ruby))?;
    Ok(host.map(|host| host_to_ruby(ruby, &host)))
}

/// `path_segments` (`src/lib.rs:1399-1444`), collected.
fn url_path_segments(ruby: &Ruby, url: &NativeUrl) -> Result<Option<Vec<String>>, Error> {
    url.read(|url| {
        url.path_segments()
            .map(|segments| segments.map(str::to_owned).collect())
    })
    .map_err(|failure| failure.into_error(ruby))
}

/// `query_pairs` (`src/lib.rs:1484-1510`): url's `Parse` over a copy of
/// the `Url`, taken under the lock.
fn url_query_pairs(ruby: &Ruby, url: &NativeUrl) -> Result<NativeParse, Error> {
    let url = url.snapshot().map_err(|panic| panic.into_error(ruby))?;
    iter::query_pairs(url).map_err(|panic| panic.into_error(ruby))
}

/// Whether url's `socket_addrs` would call its `default_port_number`: the
/// URL has a host and no port url knows (`src/lib.rs:1355-1359`).
fn url_socket_addrs_asks_for_port(ruby: &Ruby, url: &NativeUrl) -> Result<bool, Error> {
    url.read(|url| url.host().is_some() && url.port_or_known_default().is_none())
        .map_err(|failure| failure.into_error(ruby))
}

/// A resolved address as Ruby builds an `Addrinfo` from it: the IP, the port,
/// and an IPv6 scope id (`docs/contributors/design/gems/url.md`,
/// "Text, paths, and network types").
type Address = (String, u16, u32);

fn address(socket: SocketAddr) -> Address {
    match socket {
        SocketAddr::V4(v4) => (v4.ip().to_string(), v4.port(), 0),
        SocketAddr::V6(v6) => (v6.ip().to_string(), v6.port(), v6.scope_id()),
    }
}

/// `socket_addrs(|| default_port)` (`src/lib.rs:1304-1365`), on a thread of
/// its own while this one waits with the GVL released, so an interrupt ends
/// the wait (`docs/contributors/design/gems/url.md`,
/// "`socket_addrs` and the GVL"). An `io::Error` raises the `Errno` class of
/// its OS code on Unix, and `IOError` with Rust's text otherwise.
fn url_socket_addrs(
    ruby: &Ruby,
    url: &NativeUrl,
    default_port: Option<u16>,
) -> Result<Vec<Address>, Error> {
    let url = url.snapshot().map_err(|panic| panic.into_error(ruby))?;
    let outcome = gvl::in_background(ruby, move || {
        #[cfg(feature = "test-hooks")]
        wait_while_held();
        url.socket_addrs(|| default_port)
            .map(|addresses| addresses.into_iter().map(address).collect::<Vec<_>>())
            .map_err(|failure| (io_errno(&failure), failure.to_string()))
    })?;
    match outcome {
        Ok(Ok(addresses)) => Ok(addresses),
        Ok(Err((errno, message))) => Err(io_error(ruby, errno, message)),
        Err(payload) => Err(crate::panic_of(&payload).into_error(ruby)),
    }
}

/// The Ruby exception for an `io::Error`: the `Errno` class for `errno`,
/// or `IOError` with Rust's message.
fn io_error(ruby: &Ruby, errno: Option<i32>, message: String) -> Error {
    let exception = errno.map_or_else(
        || ruby.exception_io_error().new_instance((message,)),
        |errno| {
            ruby.exception_system_call_error()
                .new_instance((Option::<String>::None, errno))
        },
    );
    match exception {
        Ok(exception) => Error::from(exception),
        Err(failure) => failure,
    }
}

/// The `errno` of an `io::Error` on Unix, where Ruby's `Errno` classes
/// match it; `None` elsewhere, where Windows' codes are not errno values
/// (`docs/contributors/design/gems/rfd.md`, "The errors the gem raises
/// itself").
#[cfg(unix)]
fn io_errno(failure: &std::io::Error) -> Option<i32> {
    failure.raw_os_error()
}

#[cfg(not(unix))]
const fn io_errno(_failure: &std::io::Error) -> Option<i32> {
    None
}

/// How many waits have run with the GVL released, for the tests. A hook:
/// only a build with the `test-hooks` feature has it (`Cargo.toml`).
#[cfg(feature = "test-hooks")]
fn gvl_releases() -> usize {
    gvl::RELEASES.load(std::sync::atomic::Ordering::Relaxed)
}

/// How many lookups have run on the calling thread, for the tests. A hook.
#[cfg(feature = "test-hooks")]
fn gvl_fallbacks() -> usize {
    gvl::FALLBACKS.load(std::sync::atomic::Ordering::Relaxed)
}

/// Whether lookups wait before they resolve, and the signal that they may
/// go on, for the tests (`gvl_hold_lookups`, a hook).
#[cfg(feature = "test-hooks")]
static HOLD: (Mutex<bool>, Condvar) = (Mutex::new(false), Condvar::new());

/// Waits, on the lookup's own thread, while the tests hold lookups. No
/// Ruby value is touched under the lock.
#[cfg(feature = "test-hooks")]
fn wait_while_held() {
    let (held, released) = &HOLD;
    let guard = held.lock().unwrap_or_else(PoisonError::into_inner);
    drop(
        released
            .wait_while(guard, |held| *held)
            .unwrap_or_else(PoisonError::into_inner),
    );
}

/// Holds every lookup that starts, or lets every held one go on, so the
/// tests decide when a `socket_addrs` of a name the system resolves
/// without the network, such as `localhost`, finishes, with no clock.
/// A hook.
#[cfg(feature = "test-hooks")]
fn gvl_hold_lookups(held: bool) -> bool {
    let (lock, released) = &HOLD;
    *lock.lock().unwrap_or_else(PoisonError::into_inner) = held;
    released.notify_all();
    held
}

/// Makes the lookup thread refuse to start, or start again, so the tests
/// reach the fallback that runs the lookup on the calling thread. A hook.
#[cfg(feature = "test-hooks")]
fn gvl_refuse_threads(refused: bool) -> bool {
    gvl::REFUSE_THREADS.store(refused, std::sync::atomic::Ordering::Relaxed);
    refused
}

/// `set_fragment`, `set_query` (`src/lib.rs:1558-1666`).
fn url_set_option_str(
    ruby: &Ruby,
    url: Obj<NativeUrl>,
    name: Symbol,
    value: Option<String>,
) -> Result<(), Error> {
    let url = writable(&url)?;
    let name = name.name()?.into_owned();
    if !matches!(name.as_str(), "set_fragment" | "set_query") {
        return Err(unknown(ruby, "Url setter", &name));
    }
    url.mutate(move |url| {
        if name == "set_fragment" {
            url.set_fragment(value.as_deref());
        } else {
            url.set_query(value.as_deref());
        }
        Ok(())
    })
    .map_err(|failure| failure.into_error(ruby))
}

/// `set_path` (`src/lib.rs:1731-1789`).
fn url_set_path(ruby: &Ruby, url: Obj<NativeUrl>, path: String) -> Result<(), Error> {
    let url = writable(&url)?;
    url.mutate(move |url| {
        url.set_path(&path);
        Ok(())
    })
    .map_err(|failure| failure.into_error(ruby))
}

/// `set_port` (`src/lib.rs:1818-1897`).
fn url_set_port(ruby: &Ruby, url: Obj<NativeUrl>, port: Option<u16>) -> Result<(), Error> {
    let url = writable(&url)?;
    url.mutate(|url| unit(url.set_port(port), "url::Url::set_port"))
        .map_err(|failure| failure.into_error(ruby))
}

/// `set_host` (`src/lib.rs:1938-2082`).
fn url_set_host(ruby: &Ruby, url: Obj<NativeUrl>, host: Option<String>) -> Result<(), Error> {
    let url = writable(&url)?;
    url.mutate(move |url| url.set_host(host.as_deref()).map_err(Failure::Parse))
        .map_err(|failure| failure.into_error(ruby))
}

/// `set_ip_host` (`src/lib.rs:2127-2176`), with the address as its family
/// (4 or 6) and number.
fn url_set_ip_host(
    ruby: &Ruby,
    url: Obj<NativeUrl>,
    family: u8,
    number: u128,
) -> Result<(), Error> {
    let url = writable(&url)?;
    let address = match family {
        4 => IpAddr::V4(Ipv4Addr::from(u32::try_from(number).map_err(|_| {
            Error::new(ruby.exception_range_error(), "an IPv4 address is 32 bits")
        })?)),
        6 => IpAddr::V6(Ipv6Addr::from(number)),
        _ => {
            return Err(Error::new(
                ruby.exception_arg_error(),
                format!("no IP family {family}"),
            ))
        }
    };
    url.mutate(|url| unit(url.set_ip_host(address), "url::Url::set_ip_host"))
        .map_err(|failure| failure.into_error(ruby))
}

/// `set_password` (`src/lib.rs:2178-2261`).
fn url_set_password(
    ruby: &Ruby,
    url: Obj<NativeUrl>,
    password: Option<String>,
) -> Result<(), Error> {
    let url = writable(&url)?;
    url.mutate(move |url| {
        unit(
            url.set_password(password.as_deref()),
            "url::Url::set_password",
        )
    })
    .map_err(|failure| failure.into_error(ruby))
}

/// `set_username` and `set_scheme` (`src/lib.rs:2263-2510`).
fn url_set_str(ruby: &Ruby, url: Obj<NativeUrl>, name: Symbol, value: String) -> Result<(), Error> {
    let url = writable(&url)?;
    let name = name.name()?.into_owned();
    if !matches!(name.as_str(), "set_username" | "set_scheme") {
        return Err(unknown(ruby, "Url setter", &name));
    }
    url.mutate(move |url| {
        if name == "set_username" {
            unit(url.set_username(&value), "url::Url::set_username")
        } else {
            unit(url.set_scheme(&value), "url::Url::set_scheme")
        }
    })
    .map_err(|failure| failure.into_error(ruby))
}

/// One `PathSegmentsMut` method (`src/path_segments.rs:77-267`), or
/// `None` for `path_segments_mut()` alone.
pub enum PathOperation {
    None,
    Clear,
    PopIfEmpty,
    Pop,
    Push(String),
    Extend(Vec<String>),
}

impl PathOperation {
    /// The operation a Ruby `[name, args...]` names.
    pub fn from_ruby(ruby: &Ruby, operation: RArray) -> Result<Self, Error> {
        let name: Symbol = operation.entry(0)?;
        Ok(match name.name()?.as_ref() {
            "none" => Self::None,
            "clear" => Self::Clear,
            "pop_if_empty" => Self::PopIfEmpty,
            "pop" => Self::Pop,
            "push" => Self::Push(operation.entry(1)?),
            "extend" => Self::Extend(operation.entry(1)?),
            other => return Err(unknown(ruby, "PathSegmentsMut method", other)),
        })
    }

    /// The most the operation can lengthen the serialization by. url
    /// writes a segment percent-encoded (`src/parser.rs:1180-1200`), three
    /// bytes at most for each byte, and a few bytes more of its own around
    /// it: the slash before it (`src/path_segments.rs:250-255`), and on a
    /// `file:` URL a slash after a drive letter and one where it rewrites
    /// the path's start (`src/parser.rs:1274-1290`, `:1352-1360`). The
    /// other operations only cut.
    pub fn growth(&self) -> usize {
        const fn segment(text: &str) -> usize {
            text.len().saturating_mul(3).saturating_add(8)
        }
        match self {
            Self::None | Self::Clear | Self::PopIfEmpty | Self::Pop => 0,
            Self::Push(text) => segment(text),
            Self::Extend(texts) => texts
                .iter()
                .fold(0, |sum, text| sum.saturating_add(segment(text))),
        }
    }

    /// Runs the operation on `path`, through url's own method.
    pub fn apply(&self, path: &mut url::PathSegmentsMut<'_>) {
        match self {
            Self::None => {}
            Self::Clear => {
                path.clear();
            }
            Self::PopIfEmpty => {
                path.pop_if_empty();
            }
            Self::Pop => {
                path.pop();
            }
            Self::Push(segment) => {
                path.push(segment);
            }
            Self::Extend(segments) => {
                path.extend(segments);
            }
        }
    }
}

/// `path_segments_mut` (`src/lib.rs:1791-1801`) and one `PathSegmentsMut`
/// operation (`src/path_segments.rs:77-267`), dropped at once, which puts
/// back the rest of the URL (`docs/contributors/design/gems/url.md`,
/// "Builders that borrow a Url"). `[:none]` only asks for it, raising `Error`
/// for a cannot-be-a-base URL.
fn url_path_segments_mut(ruby: &Ruby, url: Obj<NativeUrl>, operation: RArray) -> Result<(), Error> {
    let url = writable(&url)?;
    let operation = PathOperation::from_ruby(ruby, operation)?;
    url.grow(operation.growth(), |url| {
        let Ok(mut path) = url.path_segments_mut() else {
            return Err(Failure::Unit("url::Url::path_segments_mut"));
        };
        operation.apply(&mut path);
        Ok(())
    })
    .map_err(|failure| failure.into_error(ruby))
}

/// `PathSegmentsMut`'s derived `Debug` (`src/path_segments.rs:41`) for the
/// guard a Ruby `PathSegmentsMut` stands for: a real guard made on a copy
/// of `start`, the URL as it was when the Ruby one was made, with the
/// Ruby one's `operations` run on it, so the fields a long-lived guard
/// keeps (`old_after_path_position` among them) are Rust's own.
///
/// url's `Debug` for a guard over a URL with a query or a fragment reads
/// offsets the guard has cut away, and panics or reads the wrong bytes. Where
/// it would panic, `guard_debug_panic` says so first and this raises
/// `ArgumentError` with std's text; where it reads the wrong bytes, this
/// answers them, as url does (`docs/contributors/design/gems/url.md`,
/// "`PathSegmentsMut`'s Debug").
fn path_segments_mut_debug(
    ruby: &Ruby,
    start: &NativeUrl,
    operations: RArray,
) -> Result<String, Error> {
    let operations = operations
        .into_iter()
        .map(|operation| PathOperation::from_ruby(ruby, RArray::try_convert(operation)?))
        .collect::<Result<Vec<_>, Error>>()?;
    let mut url = start.snapshot().map_err(|panic| panic.into_error(ruby))?;
    let debug = capture(move || {
        if let Some(panic) = guard_debug_panic(&url, &operations) {
            return Some(Err(panic));
        }
        let mut path = url.path_segments_mut().ok()?;
        for operation in &operations {
            operation.apply(&mut path);
        }
        Some(Ok(format!("{path:?}")))
    });
    match debug {
        Ok(Some(Ok(text))) => Ok(text),
        Ok(Some(Err(panic))) => Err(Error::new(ruby.exception_arg_error(), panic)),
        Ok(None) => Err(Failure::Unit("url::Url::path_segments_mut").into_error(ruby)),
        Err(panic) => Err(panic.into_error(ruby)),
    }
}

/// What url's `Debug` panics with for a `PathSegmentsMut` made on `start`
/// with `operations` run on it, or `None` where it formats, rightly or
/// not, or where `start` is cannot-be-a-base.
///
/// `path_segments::new` cuts the query and fragment from the serialization
/// with `take_after_path`, which keeps `query_start` and `fragment_start`
/// (`src/lib.rs:1720-1729`), and no `PathSegmentsMut` method moves them
/// (`src/path_segments.rs:77-267`). The guard's derived `Debug`
/// (`src/path_segments.rs:41`) formats `Url`'s `Debug`, whose fields
/// (`src/lib.rs:2809-2824`) slice the serialization, in this order, at
/// `path` (`path_start..` the query or fragment start, `:1391-1398`),
/// `query` (`query_start + 1..` the fragment start or the end,
/// `:1471-1483`), and `fragment` (`fragment_start + 1..`, `:1545-1550`).
/// The fields before `path` read only offsets before the path, which the
/// guard keeps. The offsets come from `start` through `Position`, which
/// reads them on a whole URL (`src/slicing.rs:185-205`), and the
/// serialization the guard holds from a copy of `start` without its query
/// and fragment, the bytes `take_after_path` leaves, with `operations` run
/// on it. The first slice std refuses is url's panic in a release build;
/// a debug build trips url's `debug_assert!`s on `query` and `fragment`
/// first, but the gem is built in release.
pub fn guard_debug_panic(start: &Url, operations: &[PathOperation]) -> Option<String> {
    let query_start = start.query().map(|_| offset(start, Position::AfterPath));
    let fragment_start = start
        .fragment()
        .map(|_| offset(start, Position::AfterQuery));
    let cut = query_start.or(fragment_start)?;
    let mut guarded = start.clone();
    guarded.set_query(None);
    guarded.set_fragment(None);
    {
        let mut path = guarded.path_segments_mut().ok()?;
        for operation in operations {
            operation.apply(&mut path);
        }
    }
    let text = guarded.as_str();
    let len = text.len();
    slice_panic(text, offset(start, Position::BeforePath), cut)
        .or_else(|| {
            query_start
                .and_then(|query| slice_panic(text, query + 1, fragment_start.unwrap_or(len)))
        })
        .or_else(|| fragment_start.and_then(|fragment| slice_panic(text, fragment + 1, len)))
}

// SPDX-SnippetBegin
// SPDX-SnippetCopyrightText: The Rust Project Developers
// SPDX-License-Identifier: MIT OR Apache-2.0
// SPDX-SnippetComment: the panic text of std's str slicing,
//   slice_error_fail_rt in library/core/src/str/mod.rs

/// What std panics with for `&text[begin..end]`, or `None` where the slice
/// is valid. `text[begin..]` panics as `text[begin..text.len()]` does.
/// The text and the order of its checks are std's `slice_error_fail_rt`
/// (`library/core/src/str/mod.rs`), which a test drives against the
/// toolchain's own panic.
pub fn slice_panic(text: &str, begin: usize, end: usize) -> Option<String> {
    if text.get(begin..end).is_some() {
        return None;
    }
    let len = text.len();
    Some(if begin > len {
        format!("start byte index {begin} is out of bounds for string of length {len}")
    } else if end > len {
        format!("end byte index {end} is out of bounds for string of length {len}")
    } else if begin > end {
        format!("byte range starts at {begin} but ends at {end}")
    } else {
        let (side, index) = if text.is_char_boundary(begin) {
            ("end", end)
        } else {
            ("start", begin)
        };
        let range = text.floor_char_boundary(index)..text.ceil_char_boundary(index);
        let inside = text[range.clone()].chars().next().unwrap_or_default();
        format!(
            "{side} byte index {index} is not a char boundary; it is inside {inside:?} (bytes {range:?} of string)"
        )
    })
}

// SPDX-SnippetEnd

/// `query_pairs_mut` (`src/lib.rs:1668-1718`) and one `Serializer` operation
/// over its `UrlQuery`, dropped at once, which puts the fragment back
/// (`docs/contributors/design/gems/url.md`, "Builders that borrow a Url").
fn url_query_pairs_mut(
    ruby: &Ruby,
    url: Obj<NativeUrl>,
    operation: RArray,
    encodings: Option<RArray>,
) -> Result<(), Error> {
    let url = writable(&url)?;
    let operation = form::Operation::from_ruby(ruby, operation)?;
    let encodings = Encodings::from_ruby(encodings)?;
    url.grow(query_growth(&operation, &encodings), |url| {
        let encode = encodings.encoder();
        let mut serializer = url.query_pairs_mut();
        if encodings.is_some() {
            serializer.encoding_override(Some(&encode));
        }
        operation.apply(&mut serializer);
        drop(serializer);
        encodings.finish().map_err(Failure::Message)
    })
    .map_err(|failure| failure.into_error(ruby))
}

/// The most a `Serializer` operation over a `UrlQuery` can lengthen the
/// serialization by: the `?` that `query_pairs_mut` adds to a URL with no
/// query (`src/lib.rs:1700-1718`), and what the operation writes, each text
/// encoded as given or as the override encoded it.
fn query_growth(operation: &form::Operation, encodings: &Encodings) -> usize {
    1_usize
        .saturating_add(operation.growth())
        .saturating_add(encodings.growth())
}

/// A path from Ruby: its bytes on Unix.
#[cfg(unix)]
fn path_from_ruby(path: RString) -> PathBuf {
    use std::os::unix::ffi::OsStringExt;
    PathBuf::from(std::ffi::OsString::from_vec(path.to_bytes().to_vec()))
}

/// A path from Ruby, which Windows takes as UTF-8.
#[cfg(not(unix))]
fn path_from_ruby(path: RString) -> Result<PathBuf, Error> {
    path.to_string().map(PathBuf::from)
}

/// A path for Ruby, in the file system's encoding on Unix.
#[cfg(unix)]
fn path_to_ruby(ruby: &Ruby, path: &std::path::Path) -> RString {
    use std::os::unix::ffi::OsStrExt;
    ruby.enc_str_new(path.as_os_str().as_bytes(), ruby.filesystem_encoding())
}

/// A path for Ruby: UTF-8 on Windows, where url builds it from UTF-8
/// (`src/lib.rs:3125-3191`).
#[cfg(not(unix))]
fn path_to_ruby(ruby: &Ruby, path: &std::path::Path) -> RString {
    ruby.str_new(&path.to_string_lossy())
}

/// `Url::from_file_path` and `from_directory_path` (`src/lib.rs:2512-2606`).
fn url_from_path(ruby: &Ruby, path: RString, directory: bool) -> Result<NativeUrl, Error> {
    #[cfg(unix)]
    let path = path_from_ruby(path);
    #[cfg(not(unix))]
    let path = path_from_ruby(path)?;
    guarded(ruby, move || {
        let (url, function) = if directory {
            (
                Url::from_directory_path(&path),
                "url::Url::from_directory_path",
            )
        } else {
            (Url::from_file_path(&path), "url::Url::from_file_path")
        };
        url.map(NativeUrl::new)
            .map_err(|()| Failure::Unit(function).into_error(ruby))
    })
}

/// `to_file_path` (`src/lib.rs:2693-2757`).
fn url_to_file_path(ruby: &Ruby, url: &NativeUrl) -> Result<RString, Error> {
    let path = url
        .read(Url::to_file_path)
        .map_err(|failure| failure.into_error(ruby))?;
    path.map(|path| path_to_ruby(ruby, &path))
        .map_err(|()| Failure::Unit("url::Url::to_file_path").into_error(ruby))
}

/// The `Position` named `name` (`src/slicing.rs:104-122`).
pub fn position(ruby: &Ruby, name: Symbol) -> Result<Position, Error> {
    Ok(match name.name()?.as_ref() {
        "BeforeScheme" => Position::BeforeScheme,
        "AfterScheme" => Position::AfterScheme,
        "BeforeUsername" => Position::BeforeUsername,
        "AfterUsername" => Position::AfterUsername,
        "BeforePassword" => Position::BeforePassword,
        "AfterPassword" => Position::AfterPassword,
        "BeforeHost" => Position::BeforeHost,
        "AfterHost" => Position::AfterHost,
        "BeforePort" => Position::BeforePort,
        "AfterPort" => Position::AfterPort,
        "BeforePath" => Position::BeforePath,
        "AfterPath" => Position::AfterPath,
        "BeforeQuery" => Position::BeforeQuery,
        "AfterQuery" => Position::AfterQuery,
        "BeforeFragment" => Position::BeforeFragment,
        "AfterFragment" => Position::AfterFragment,
        other => {
            return Err(Error::new(
                ruby.exception_arg_error(),
                format!("no Position variant {other}"),
            ))
        }
    })
}

/// The byte offset of `position` in `url`, found through url's own
/// `Index<RangeTo<Position>>`, which panics only where `past_the_end`
/// refuses, so callers ask it first, or name no password position.
fn offset(url: &Url, position: Position) -> usize {
    url[..position].len()
}

/// What Rust's indexing panics with when `position` is `BeforePassword` or
/// `AfterPassword` on a URL that has an authority and nothing after its
/// `//`, such as `x://`: url reads `byte_at(username_end)`, and
/// `username_end` is the serialization's length (`src/slicing.rs:145`,
/// `:154`; `src/lib.rs:2770-2772`). Every slice that names such a position
/// reaches it, so `url_slice` checks both ends first
/// (`docs/contributors/design/gems/url.md`, "Inputs url panics on").
pub fn past_the_end(url: &Url, position: Position) -> Option<String> {
    let password = matches!(position, Position::BeforePassword | Position::AfterPassword);
    let nothing_after_slashes = url.as_str().len() == url.scheme().len() + "://".len();
    (password && url.has_authority() && nothing_after_slashes).then(|| {
        let len = url.as_str().len();
        format!("index out of bounds: the len is {len} but the index is {len}")
    })
}

/// What Rust's string slicing panics with when `url[start..end]` runs
/// backward, as url's `Index<Range<Position>>` slices its serialization
/// (`src/slicing.rs:34-39`), or `None`
/// (`docs/contributors/design/gems/url.md`, "Slicing"). The text is std's,
/// which a test drives.
pub fn backward(url: &Url, start: Position, end: Position) -> Option<String> {
    let (from, to) = (offset(url, start), offset(url, end));
    (from > to).then(|| format!("byte range starts at {from} but ends at {to}"))
}

/// `url[start..end]` through url's four `Index` impls
/// (`src/slicing.rs:13-39`), `None` standing for an open end.
fn url_slice(
    ruby: &Ruby,
    url: &NativeUrl,
    start: Option<Symbol>,
    end: Option<Symbol>,
) -> Result<String, Error> {
    let start = start.map(|name| position(ruby, name)).transpose()?;
    let end = end.map(|name| position(ruby, name)).transpose()?;
    url.read(|url| {
        if let Some(message) = [start, end]
            .into_iter()
            .flatten()
            .find_map(|position| past_the_end(url, position))
        {
            return Err(message);
        }
        match (start, end) {
            (None, None) => Ok(url[..].to_owned()),
            (Some(start), None) => Ok(url[start..].to_owned()),
            (None, Some(end)) => Ok(url[..end].to_owned()),
            (Some(start), Some(end)) => {
                backward(url, start, end).map_or_else(|| Ok(url[start..end].to_owned()), Err)
            }
        }
    })
    .map_err(|failure| failure.into_error(ruby))?
    .map_err(|message| Error::new(ruby.exception_range_error(), message))
}

/// The test hooks, private singleton methods of `Native` that only a build
/// with the `test-hooks` feature has (`Cargo.toml`), so a gem built without
/// the option has none, and `rbs:parity` needs no signature for them.
/// `Native::TEST_HOOKS` marks such a build, so the packaging check refuses
/// any package that has it.
#[cfg(feature = "test-hooks")]
fn define_test_hooks(native: RModule) -> Result<(), Error> {
    native.const_set("TEST_HOOKS", true)?;
    let hooks = native.singleton_class()?;
    hooks.define_private_method("gvl_releases", function!(gvl_releases, 0))?;
    hooks.define_private_method("gvl_fallbacks", function!(gvl_fallbacks, 0))?;
    hooks.define_private_method("gvl_hold_lookups", function!(gvl_hold_lookups, 1))?;
    hooks.define_private_method("gvl_refuse_threads", function!(gvl_refuse_threads, 1))?;
    hooks.define_private_method("string_len", function!(crate::lengths::string_len, 1))?;
    hooks.define_private_method("string_bytes", function!(crate::lengths::string_bytes, 1))?;
    hooks.define_private_method("array_len", function!(crate::lengths::array_len, 1))?;
    hooks.define_private_method("array_values", function!(crate::lengths::array_values, 1))?;
    Ok(())
}

pub fn define(native: RModule) -> Result<(), Error> {
    #[cfg(feature = "test-hooks")]
    define_test_hooks(native)?;
    native.define_singleton_method("url_parse", function!(url_parse, 1))?;
    native.define_singleton_method("url_options_parse", function!(url_options_parse, 4))?;
    native.define_singleton_method("url_join", function!(url_join, 2))?;
    native.define_singleton_method("url_make_relative", function!(url_make_relative, 2))?;
    native.define_singleton_method("url_clone", function!(url_clone, 1))?;
    native.define_singleton_method("url_as_str", function!(url_as_str, 1))?;
    native.define_singleton_method("url_debug", function!(url_debug, 1))?;
    native.define_singleton_method("url_origin", function!(url_origin, 1))?;
    native.define_singleton_method("url_str", function!(url_str, 2))?;
    native.define_singleton_method("url_option_str", function!(url_option_str, 2))?;
    native.define_singleton_method("url_bool", function!(url_bool, 2))?;
    native.define_singleton_method("url_port", function!(url_port, 2))?;
    native.define_singleton_method("url_host", function!(url_host, 1))?;
    native.define_singleton_method("url_path_segments", function!(url_path_segments, 1))?;
    native.define_singleton_method("url_query_pairs", function!(url_query_pairs, 1))?;
    native.define_singleton_method(
        "url_socket_addrs_asks_for_port",
        function!(url_socket_addrs_asks_for_port, 1),
    )?;
    native.define_singleton_method("url_socket_addrs", function!(url_socket_addrs, 2))?;
    native.define_singleton_method("url_set_option_str", function!(url_set_option_str, 3))?;
    native.define_singleton_method("url_set_path", function!(url_set_path, 2))?;
    native.define_singleton_method("url_set_port", function!(url_set_port, 2))?;
    native.define_singleton_method("url_set_host", function!(url_set_host, 2))?;
    native.define_singleton_method("url_set_ip_host", function!(url_set_ip_host, 3))?;
    native.define_singleton_method("url_set_password", function!(url_set_password, 2))?;
    native.define_singleton_method("url_set_str", function!(url_set_str, 3))?;
    native.define_singleton_method("url_path_segments_mut", function!(url_path_segments_mut, 2))?;
    native.define_singleton_method(
        "path_segments_mut_debug",
        function!(path_segments_mut_debug, 2),
    )?;
    native.define_singleton_method("url_query_pairs_mut", function!(url_query_pairs_mut, 3))?;
    native.define_singleton_method("url_from_path", function!(url_from_path, 2))?;
    native.define_singleton_method("url_to_file_path", function!(url_to_file_path, 1))?;
    native.define_singleton_method("url_slice", function!(url_slice, 3))?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::{
        backward, change_or_restore, change_within, guard_debug_panic, past_the_end, placeholder,
        prepare, query_growth, slice_panic, NativeUrl, PathOperation, LONGEST, PARSES,
    };
    use crate::copy::Copied;
    use crate::form::{Encodings, Operation};
    use crate::Panic;
    use std::sync::Mutex;
    use url::{ParseError, Position, Url};

    /// Held by each test that makes a URL of 4 GiB, so that one runs at a
    /// time and the test run holds the memory of one.
    static FOUR_GIB: Mutex<()> = Mutex::new(());

    #[test]
    fn the_placeholder_is_a_url_and_a_copy_replaces_it() {
        prepare().expect("about:blank is a URL");
        assert_eq!(placeholder().as_str(), "about:blank");
        let native = NativeUrl::default();
        let url = Url::parse("https://example.com/a?b#c").expect("a URL");
        native.load(url.clone());
        assert_eq!(native.dump().expect("a clone"), url);
    }

    #[test]
    fn an_allocator_makes_no_crate_parse() {
        prepare().expect("about:blank is a URL");
        crate::iter::prepare().expect("an empty query is read");
        let before = PARSES.load(std::sync::atomic::Ordering::SeqCst);
        drop(NativeUrl::default());
        drop(crate::iter::NativeParse::default());
        assert_eq!(PARSES.load(std::sync::atomic::Ordering::SeqCst), before);
    }

    #[test]
    fn a_backward_slice_is_refused_with_the_panic_rusts_slicing_raises() {
        let url = Url::parse("https://example.com/a?b#c").expect("a URL");
        assert!(backward(&url, Position::BeforePath, Position::AfterQuery).is_none());
        // Without a password, both positions are the same byte.
        assert!(backward(&url, Position::AfterPassword, Position::BeforePassword).is_none());
        let message = backward(&url, Position::AfterPath, Position::BeforePath).expect("refused");
        assert_eq!(message, "byte range starts at 21 but ends at 19");
        let payload =
            std::panic::catch_unwind(|| url[Position::AfterPath..Position::BeforePath].len())
                .expect_err("Rust's slicing panics where the gem refuses");
        assert_eq!(crate::panic_of(&payload).0, message);
    }

    #[test]
    fn a_password_position_past_the_end_is_refused_where_and_as_url_panics() {
        let everywhere = [
            Position::BeforeScheme,
            Position::AfterScheme,
            Position::BeforeUsername,
            Position::AfterUsername,
            Position::BeforePassword,
            Position::AfterPassword,
            Position::BeforeHost,
            Position::AfterHost,
            Position::BeforePort,
            Position::AfterPort,
            Position::BeforePath,
            Position::AfterPath,
            Position::BeforeQuery,
            Position::AfterQuery,
            Position::BeforeFragment,
            Position::AfterFragment,
        ];
        let mut refused = 0;
        for text in [
            "x://",
            "foo://",
            "x://h",
            "x://@h",
            "x://u:p@h",
            "x:///",
            "x://?q",
            "x://#f",
            "file:///",
            "x:a",
            "https://example.com/a?b#c",
        ] {
            let url = Url::parse(text).expect("a URL");
            for position in everywhere {
                let panic = std::panic::catch_unwind(|| url[..position].len()).err();
                let refusal = past_the_end(&url, position);
                assert_eq!(
                    refusal,
                    panic.map(|payload| crate::panic_of(&payload).0),
                    "{text} at {position:?}"
                );
                refused += usize::from(refusal.is_some());
            }
        }
        assert_eq!(refused, 4, "x:// and foo://, at two positions each");
        let url = Url::parse("x://").expect("a URL");
        assert_eq!(
            past_the_end(&url, Position::AfterPassword).as_deref(),
            Some("index out of bounds: the len is 4 but the index is 4")
        );
    }

    // SPDX-SnippetBegin
    // SPDX-SnippetCopyrightText: 2013-2025 The rust-url developers
    // SPDX-License-Identifier: MIT OR Apache-2.0
    // SPDX-SnippetComment: the Debug text of url 2.5.9's PathSegmentsMut
    //   (src/path_segments.rs:41-47), which this test pins

    #[test]
    fn a_replayed_guard_debugs_as_the_long_lived_one() {
        let mut url = Url::parse("https://example.com/a").expect("a URL");
        let mut live = url.path_segments_mut().expect("a base");
        live.push("d");
        let expected = format!("{live:?}");
        drop(live);
        assert_eq!(
            expected,
            "PathSegmentsMut { url: Url { scheme: \"https\", cannot_be_a_base: false, username: \"\", \
             password: None, host: Some(Domain(\"example.com\")), port: None, path: \"/a/d\", query: None, \
             fragment: None }, after_first_slash: 20, after_path: \"\", old_after_path_position: 21 }"
        );
        let mut start = Url::parse("https://example.com/a").expect("a URL");
        let mut replayed = start.path_segments_mut().expect("a base");
        PathOperation::Push("d".to_owned()).apply(&mut replayed);
        assert_eq!(format!("{replayed:?}"), expected);
    }

    // SPDX-SnippetEnd

    /// The message `catch_unwind` takes from `operation`'s panic, or `None`.
    fn panic_text<T>(operation: impl FnOnce() -> T) -> Option<String> {
        std::panic::catch_unwind(std::panic::AssertUnwindSafe(operation))
            .err()
            .map(|payload| crate::panic_of(&payload).0)
    }

    #[test]
    fn slice_panic_words_stds_own_panic() {
        let cases: [(&str, usize, usize); 9] = [
            ("abcdef", 1, 4),
            ("abcdef", 6, 6),
            ("abcdef", 7, 9),
            ("abcdef", 2, 9),
            ("abcdef", 5, 3),
            ("a\u{e9}b", 2, 3),
            ("a\u{e9}b", 0, 2),
            ("a\u{1f600}", 3, 5),
            ("a\u{e9}", 9, 1),
        ];
        for (text, begin, end) in cases {
            assert_eq!(
                slice_panic(text, begin, end),
                panic_text(|| text[begin..end].len()),
                "{text:?}[{begin}..{end}]"
            );
            assert_eq!(
                slice_panic(text, begin, text.len()),
                panic_text(|| text[begin..].len()),
                "{text:?}[{begin}..]"
            );
        }
    }

    // SPDX-SnippetBegin
    // SPDX-SnippetCopyrightText: 2013-2025 The rust-url developers
    // SPDX-License-Identifier: MIT OR Apache-2.0
    // SPDX-SnippetComment: the Debug text of url 2.5.9's PathSegmentsMut
    //   (src/path_segments.rs:41-47) over a URL with a query or fragment,
    //   which this test pins

    /// Where url's `Debug` reads a field, so which `debug_assert!` a debug
    /// build trips before the release build's slice.
    #[derive(PartialEq, Eq)]
    enum Field {
        Path,
        QueryOrFragment,
        None,
    }

    #[test]
    fn guard_debug_panic_predicts_urls_own_debug() {
        let cases = [
            (
                "https://example.com/a?b",
                vec![],
                Field::QueryOrFragment,
                Some("start byte index 22 is out of bounds for string of length 21"),
            ),
            (
                "https://example.com/abc?q",
                vec![PathOperation::Pop],
                Field::Path,
                Some("end byte index 23 is out of bounds for string of length 20"),
            ),
            (
                "https://example.com/abc#f",
                vec![PathOperation::Clear],
                Field::Path,
                Some("end byte index 23 is out of bounds for string of length 20"),
            ),
            (
                "https://example.com/a#c",
                vec![],
                Field::QueryOrFragment,
                Some("start byte index 22 is out of bounds for string of length 21"),
            ),
            (
                "https://example.com/a?b#c",
                vec![PathOperation::Push("x".to_owned())],
                Field::QueryOrFragment,
                Some("start byte index 24 is out of bounds for string of length 23"),
            ),
            (
                "https://example.com/a?bcd#e",
                vec![PathOperation::Push("x".to_owned())],
                Field::QueryOrFragment,
                Some("end byte index 25 is out of bounds for string of length 23"),
            ),
            (
                "https://example.com/a?b",
                vec![PathOperation::Push("xyz".to_owned())],
                Field::QueryOrFragment,
                None,
            ),
            (
                "https://example.com/a",
                vec![PathOperation::Push("d".to_owned())],
                Field::None,
                None,
            ),
        ];
        for (input, operations, field, expected) in cases {
            let start = Url::parse(input).expect("a URL");
            let predicted = guard_debug_panic(&start, &operations);
            assert_eq!(predicted.as_deref(), expected, "{input}");
            let mut url = start.clone();
            let real = panic_text(|| {
                let mut path = url.path_segments_mut().expect("a base");
                for operation in &operations {
                    operation.apply(&mut path);
                }
                format!("{path:?}")
            });
            // url's `debug_assert!(self.byte_at(..) == ..)` in `query` and
            // `fragment` (src/lib.rs:1474-1478, :1547) panics before their
            // slice in a debug build, as `cargo test` builds; `path` has
            // none. So the release build's panic is compared wherever a
            // debug build reaches it, and everywhere under `--release`.
            if cfg!(debug_assertions) && field == Field::QueryOrFragment {
                assert!(
                    real.is_some(),
                    "{input}: a debug build trips url's debug_assert!"
                );
            } else {
                assert_eq!(real, predicted, "{input}");
            }
        }
    }

    // SPDX-SnippetEnd

    /// url's real panic for a URL of 4 GiB or more, which the gem raises as
    /// url's `ParseError::Overflow` (`docs/contributors/design/gems/url.md`,
    /// "Inputs url panics on"). A query takes 256 pairs of 16 MiB, which
    /// puts the serialization past `u32::MAX`, and putting the fragment
    /// back when the serializer drops reads its length through
    /// `to_u32(..).unwrap()` (`src/lib.rs:1610`). The pairs go in one at
    /// a time, so only the serialization holds 4 GiB, and the change runs
    /// as `NativeUrl::grow` runs one, with the growth the gem counts for
    /// the pairs, so the copy it takes puts the Url back. The test runs on
    /// every system, and a system without the memory fails it.
    #[test]
    fn a_change_to_4_gib_panics_with_the_overflow_the_gem_raises() {
        const PAIR: usize = 16 << 20;
        const PAIRS: usize = 256;
        let _alone = FOUR_GIB.lock();
        let mut url = Url::parse("https://example.com/?q#top").expect("a URL");
        let name = "a".repeat(PAIR);
        let growth = Operation::AppendKeyOnly(name.clone()).growth() * PAIRS;
        let panic = change_within(&mut url, growth, |url| {
            let mut query = url.query_pairs_mut();
            for _ in 0..PAIRS {
                query.append_key_only(&name);
            }
        })
        .expect_err("url panics past u32::MAX");
        assert_eq!(
            panic,
            Panic("called `Result::unwrap()` on an `Err` value: Overflow".to_owned())
        );
        assert_eq!(panic.parse_error(), Some(ParseError::Overflow));
        assert_eq!(url.as_str(), "https://example.com/?q#top");
    }

    /// A change that leaves a serialization longer than `u32::MAX` with no
    /// panic in url: `set_fragment` to a fragment of 4 GiB makes no offset
    /// arithmetic that can wrap. `change_or_restore` puts the Url back and
    /// answers the `Overflow` url's real panic gives. The wrap itself
    /// (`restore_after_path`, `src/lib.rs:1803-1817`) is a release build's:
    /// a debug build, which this test runs in, panics at the addition, so
    /// the Ruby tests drive it through `set_path` and `path_segments_mut`.
    #[test]
    fn a_change_past_4_gib_with_no_panic_puts_the_url_back() {
        let _alone = FOUR_GIB.lock();
        let kept = "http://h/?q#frag";
        let mut url = Url::parse(kept).expect("a URL");
        let fragment = "a".repeat(u32::MAX as usize);
        let panic = change_or_restore(&mut url, |url| url.set_fragment(Some(&fragment)))
            .expect_err("a serialization past u32::MAX");
        assert_eq!(panic.parse_error(), Some(ParseError::Overflow));
        assert_eq!(url.as_str(), kept);
        assert_eq!(url.query(), Some("q"));
        assert_eq!(url.fragment(), Some("frag"));
    }

    #[test]
    fn a_panic_mid_mutation_puts_the_url_back() {
        let mut url = Url::parse("https://example.com/").expect("a URL");
        let outcome = change_or_restore(&mut url, |url| {
            url.set_path("/changed");
            panic!("mid-change");
        });
        assert!(outcome.is_err());
        assert_eq!(url.as_str(), "https://example.com/");

        let changed = change_or_restore(&mut url, |url| url.set_path("/kept"));
        assert!(changed.is_ok());
        assert_eq!(url.as_str(), "https://example.com/kept");
    }

    /// A change whose result could pass `LONGEST` runs on a copy, so a
    /// panic in it puts the Url back, as `change_or_restore` does.
    #[test]
    fn a_change_that_could_pass_the_longest_puts_the_url_back() {
        let mut url = Url::parse("https://example.com/").expect("a URL");
        let growth = LONGEST - url.as_str().len() + 1;
        let outcome = change_within(&mut url, growth, |url| {
            url.set_path("/changed");
            panic!("mid-change");
        });
        assert!(outcome.is_err());
        assert_eq!(url.as_str(), "https://example.com/");
    }

    /// A change whose result stays within `LONGEST` takes no copy, which is
    /// what makes a loop of them cost what url's loop costs: so a panic in
    /// it, which url's source rules out for the changes that run this way,
    /// would leave the change half made.
    #[test]
    fn a_change_within_the_longest_takes_no_copy() {
        let mut url = Url::parse("https://example.com/").expect("a URL");
        let growth = LONGEST - url.as_str().len();
        let outcome = change_within(&mut url, growth, |url| {
            url.set_path("/changed");
            panic!("mid-change");
        });
        assert!(outcome.is_err());
        assert_eq!(url.as_str(), "https://example.com/changed");
    }

    /// Segments whose every byte url percent-encodes, and the segments
    /// url rewrites (dots, drive letters, tabs), on special, `file:`, and
    /// other URLs, with and without a path, query, or fragment.
    const URLS: [&str; 10] = [
        "http://h/",
        "http://h/a/b?q#f",
        "file:///",
        "file:///C:",
        "file:///C:/",
        "file://host/",
        "foo://h",
        "foo://h/?q",
        "foo:/",
        "foo://h#f",
    ];

    #[test]
    fn a_path_operation_lengthens_a_url_by_no_more_than_its_growth() {
        let worst = "\u{10FFFF}".repeat(8);
        let segments = [
            "",
            ".",
            "..",
            ".\t.",
            "\t.",
            "a/b\\c?d#e%",
            " ",
            &worst,
            "C:",
            "c|",
            "C:/x",
            "%2e%2e",
        ];
        for input in URLS {
            for segment in segments {
                let operations = [
                    PathOperation::Push(segment.to_owned()),
                    PathOperation::Extend(vec![
                        segment.to_owned(),
                        worst.clone(),
                        segment.to_owned(),
                    ]),
                    PathOperation::None,
                    PathOperation::Pop,
                ];
                for operation in operations {
                    let mut url = Url::parse(input).expect("a URL");
                    let before = url.as_str().len();
                    operation.apply(&mut url.path_segments_mut().expect("a base"));
                    let grew = url.as_str().len().saturating_sub(before);
                    assert!(
                        grew <= operation.growth(),
                        "{input} grew {grew} > {} for {segment:?}",
                        operation.growth()
                    );
                }
            }
        }
    }

    #[test]
    fn a_query_operation_lengthens_a_url_by_no_more_than_its_growth() {
        let worst = "\u{10FFFF}".repeat(8);
        let operations = [
            Operation::None,
            Operation::Clear,
            Operation::AppendPair(worst.clone(), worst.clone()),
            Operation::AppendKeyOnly(worst.clone()),
            Operation::ExtendPairs(vec![
                (worst.clone(), String::new()),
                (String::new(), worst.clone()),
            ]),
            Operation::ExtendKeysOnly(vec![worst, " ".to_owned()]),
        ];
        let none = Encodings::none();
        for input in URLS {
            for operation in &operations {
                let mut url = Url::parse(input).expect("a URL");
                let before = url.as_str().len();
                operation.apply(&mut url.query_pairs_mut());
                let grew = url.as_str().len().saturating_sub(before);
                let growth = query_growth(operation, &none);
                assert!(grew <= growth, "{input} grew {grew} > {growth}");
            }
        }
    }
}
