// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The bundle check that mac-notification-sys's `set_application` defeats,
//! with `preview-macos-un`.

use std::sync::OnceLock;

use notify_rust::error::MacOsError;

/// Whether the process had no bundle identifier when it first called
/// `set_application`, recorded before that call. mac-notification-sys's
/// `set_application` swaps `NSBundle`'s `bundleIdentifier` for the main
/// bundle's, even when it fails (mac-notification-sys 0.6.15
/// `objc/notify.m:17-30`, `objc/notify.h:26-45`), so afterwards notify-rust's
/// `check_bundle` passes in a process with no bundle, and
/// `UNUserNotificationCenter` then throws an Objective-C exception that aborts
/// the process. Once this is `true`, every call that would reach the center is
/// refused with `NoBundleIdentifier`, what `check_bundle` reported before the
/// swap.
static UNBUNDLED_BEFORE_SWAP: OnceLock<bool> = OnceLock::new();

/// Records, before the process's first `set_application`, whether
/// `check_bundle` failed.
pub fn record_bundle() {
    UNBUNDLED_BEFORE_SWAP.get_or_init(|| notify_rust::check_bundle().is_err());
}

/// Whether a call that reaches `UNUserNotificationCenter` must be refused.
fn swapped_outside_bundle() -> bool {
    UNBUNDLED_BEFORE_SWAP.get().copied().unwrap_or(false)
}

/// `MacOsError::NoBundleIdentifier`, as notify-rust's `check_bundle`
/// returns it (mac-usernotifications `src/lib.rs:236-244`), when
/// a process without a bundle has called `set_application`.
///
/// # Errors
///
/// `NoBundleIdentifier`.
pub fn refusal() -> Result<(), MacOsError> {
    if swapped_outside_bundle() {
        Err(MacOsError::NoBundleIdentifier)
    } else {
        Ok(())
    }
}

/// [`refusal`] as notify-rust's own error, as its `show` returns
/// `ErrorKind::MacUserNotifications` (`src/error.rs:37-38`).
///
/// # Errors
///
/// The same, as notify-rust's error.
pub fn refused_show() -> notify_rust::error::Result<()> {
    refusal().map_err(|failure| {
        notify_rust::error::Error::from(notify_rust::error::ErrorKind::MacUserNotifications(
            failure,
        ))
    })
}

#[cfg(test)]
mod tests {
    use super::swapped_outside_bundle;

    #[test]
    fn nothing_is_refused_before_set_application() {
        assert!(!swapped_outside_bundle());
    }
}
