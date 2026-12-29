// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! Building the notification that a Ruby `Notification` holds.

use std::sync::{Mutex, PoisonError};

use crate::{capture, Panic};

/// Fills `slot` with what `make` builds, catching a panic, which leaves
/// `slot` empty.
///
/// # Errors
///
/// The panic.
pub fn initialize_with(
    slot: &Mutex<Option<notify_rust::Notification>>,
    make: impl FnOnce() -> notify_rust::Notification,
) -> Result<(), Panic> {
    let notification = capture(make)?;
    *slot.lock().unwrap_or_else(PoisonError::into_inner) = Some(notification);
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::initialize_with;
    use crate::Panic;
    use std::sync::Mutex;

    /// A constructor that panics, as `exe_name` does without a UTF-8
    /// executable name, raises instead of aborting and leaves the
    /// notification empty.
    #[test]
    fn a_panicking_constructor_leaves_the_notification_empty() {
        let slot = Mutex::new(None);
        let outcome = initialize_with(&slot, || panic!("no executable name"));
        assert_eq!(outcome, Err(Panic("no executable name".to_owned())));
        assert!(slot.lock().expect("unpoisoned").is_none());
        assert_eq!(
            initialize_with(&slot, notify_rust::Notification::new),
            Ok(())
        );
        assert!(slot.lock().expect("unpoisoned").is_some());
    }
}
