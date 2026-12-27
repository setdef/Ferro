// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! `Url`, `ParseOptions`, `PathSegmentsMut`, and slicing (url 2.5.9
//! `src/lib.rs`, `src/path_segments.rs`, `src/slicing.rs`).

use std::borrow::Cow;
use std::cell::RefCell;
use std::net::{IpAddr, Ipv4Addr, Ipv6Addr, SocketAddr};
use std::ops::Deref;
use std::path::PathBuf;
#[cfg(feature = "test-hooks")]
use std::sync::{Condvar, Mutex, PoisonError};

use ferro_url_core::form;
use ferro_url_core::native_url::{
    backward, guard_debug_panic, past_the_end, position_named, query_growth, unit, PathOperation,
    UrlCell,
};
use ferro_url_core::values::syntax_violation_name;
use ferro_url_core::{capture, panic_of, Failure};
use magnus::{
    function, prelude::*, typed_data::Obj, Error, RArray, RModule, RString, Ruby, Symbol, Value,
};
use url::{Position, Url};

use crate::copy::Copied;
use crate::form::{encodings_from_ruby, operation_from_ruby};
use crate::gvl;
use crate::iter::{self, NativeParse};
use crate::values::{host_to_ruby, origin_to_ruby, parse_error};
use crate::{guarded, Raise};

/// The Ruby `Ferro::Url::Native::Url`, which `Ferro::Url::Url` holds.
///
/// It holds the `Url` in a `UrlCell`, whose methods its callers use; they
/// build Ruby values only once the lock is released
/// (`gems/url/docs/contributors/design.md`, "Nothing of Ruby's under a Url's
/// lock").
#[magnus::wrap(
    class = "Ferro::Url::Native::Url",
    free_immediately,
    size,
    frozen_shareable
)]
pub struct NativeUrl(UrlCell);

impl NativeUrl {
    pub const fn new(url: Url) -> Self {
        Self(UrlCell::new(url))
    }
}

impl Deref for NativeUrl {
    type Target = UrlCell;

    fn deref(&self) -> &UrlCell {
        &self.0
    }
}

/// The `Url` a Ruby allocator makes (`UrlCell::default`).
impl Default for NativeUrl {
    fn default() -> Self {
        Self(UrlCell::default())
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
/// the native URL is reached.
pub fn writable(url: &Obj<NativeUrl>) -> Result<&NativeUrl, Error> {
    url.check_frozen()?;
    Ok(url)
}

/// `ArgumentError` for a name the Ruby side never sends.
fn unknown(ruby: &Ruby, what: &str, name: &str) -> Error {
    Error::new(ruby.exception_arg_error(), format!("no {what} {name}"))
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
/// (`gems/url/docs/contributors/design.md`, "Nothing of Ruby's under a
/// Url's lock").
fn url_options_parse(
    ruby: &Ruby,
    input: String,
    base: Option<&NativeUrl>,
    encoding: Option<Value>,
    violation: Option<Value>,
) -> Result<NativeUrl, Error> {
    let base = base
        .map(|url| url.snapshot())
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
/// and an IPv6 scope id.
type Address = (String, u16, u32);

fn address(socket: SocketAddr) -> Address {
    match socket {
        SocketAddr::V4(v4) => (v4.ip().to_string(), v4.port(), 0),
        SocketAddr::V6(v6) => (v6.ip().to_string(), v6.port(), v6.scope_id()),
    }
}

/// `socket_addrs(|| default_port)` (`src/lib.rs:1304-1365`), on a thread of
/// its own while this one waits with the GVL released, so an interrupt ends
/// the wait (`gvl.rs`). An `io::Error` raises the `Errno` class of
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
        Err(payload) => Err(panic_of(&payload).into_error(ruby)),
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
/// (`docs/contributors/design/translation.md`, "Errors").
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
    ferro_url_core::gvl::RELEASES.load(std::sync::atomic::Ordering::Relaxed)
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

/// The `PathSegmentsMut` operation a Ruby `[name, args...]` names.
fn path_operation_from_ruby(ruby: &Ruby, operation: RArray) -> Result<PathOperation, Error> {
    let name: Symbol = operation.entry(0)?;
    Ok(match name.name()?.as_ref() {
        "none" => PathOperation::None,
        "clear" => PathOperation::Clear,
        "pop_if_empty" => PathOperation::PopIfEmpty,
        "pop" => PathOperation::Pop,
        "push" => PathOperation::Push(operation.entry(1)?),
        "extend" => PathOperation::Extend(operation.entry(1)?),
        other => return Err(unknown(ruby, "PathSegmentsMut method", other)),
    })
}

/// `path_segments_mut` (`src/lib.rs:1791-1801`) and one `PathSegmentsMut`
/// operation (`src/path_segments.rs:77-267`), dropped at once, which puts
/// back the rest of the URL (`gems/url/docs/contributors/design.md`,
/// "Builders that borrow a Url"). `[:none]` only asks for it, raising `Error`
/// for a cannot-be-a-base URL.
fn url_path_segments_mut(ruby: &Ruby, url: Obj<NativeUrl>, operation: RArray) -> Result<(), Error> {
    let url = writable(&url)?;
    let operation = path_operation_from_ruby(ruby, operation)?;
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
/// answers them, as url does.
fn path_segments_mut_debug(
    ruby: &Ruby,
    start: &NativeUrl,
    operations: RArray,
) -> Result<String, Error> {
    let operations = operations
        .into_iter()
        .map(|operation| path_operation_from_ruby(ruby, RArray::try_convert(operation)?))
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

/// `query_pairs_mut` (`src/lib.rs:1668-1718`) and one `Serializer` operation
/// over its `UrlQuery`, dropped at once, which puts the fragment back
/// (`gems/url/docs/contributors/design.md`, "Builders that borrow a Url").
fn url_query_pairs_mut(
    ruby: &Ruby,
    url: Obj<NativeUrl>,
    operation: RArray,
    encodings: Option<RArray>,
) -> Result<(), Error> {
    let url = writable(&url)?;
    let operation = operation_from_ruby(ruby, operation)?;
    let encodings = encodings_from_ruby(encodings)?;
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

/// The `Position` named `name`, or `ArgumentError` for a name the Ruby side
/// never sends.
pub fn position(ruby: &Ruby, name: Symbol) -> Result<Position, Error> {
    let name = name.name()?;
    position_named(&name).ok_or_else(|| {
        Error::new(
            ruby.exception_arg_error(),
            format!("no Position variant {name}"),
        )
    })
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
