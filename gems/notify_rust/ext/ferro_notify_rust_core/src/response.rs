// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! What notify-rust's Linux handle answers a wait with, and how its async
//! methods refuse a dbus-rs handle.

use notify_rust::NotificationResponse;

/// What notify-rust's async methods panic with on a dbus-rs handle
/// (`src/xdg/mod.rs:190`, `:233`), as Rust's `unimplemented!` words it,
/// which the gem raises as `NotImplementedError` instead.
pub const DBUS_ASYNC: &str =
    "not implemented: async methods are not supported with the `dbus` backend";

// SPDX-SnippetBegin
// SPDX-SnippetCopyrightText: 2017 Hendrik Sollich
// SPDX-License-Identifier: MIT OR Apache-2.0
// SPDX-SnippetComment: the response-to-string mapping of
//   notify-rust 4.19.1 src/xdg/mod.rs:119-124

/// The string `wait_for_action` passes its closure for `response`, or
/// `None` for a reply, which XDG never sends (`src/xdg/mod.rs:119-124`).
#[must_use]
pub fn action_of(response: &NotificationResponse) -> Option<String> {
    match response {
        NotificationResponse::Default => Some("default".to_owned()),
        NotificationResponse::Action(action) => Some(action.clone()),
        NotificationResponse::Reply(_) => None,
        NotificationResponse::Closed(_) => Some("__closed".to_owned()),
    }
}

// SPDX-SnippetEnd

#[cfg(test)]
mod tests {
    use super::{action_of, DBUS_ASYNC};
    use notify_rust::{CloseReason, NotificationResponse};

    #[test]
    fn wait_for_action_passes_the_strings_notify_rust_does() {
        assert_eq!(
            action_of(&NotificationResponse::Default).as_deref(),
            Some("default")
        );
        assert_eq!(
            action_of(&NotificationResponse::Action("ok".into())).as_deref(),
            Some("ok")
        );
        assert_eq!(action_of(&NotificationResponse::Reply("hi".into())), None);
        assert_eq!(
            action_of(&NotificationResponse::Closed(CloseReason::Expired)).as_deref(),
            Some("__closed")
        );
    }

    /// The text the gem raises is the panic notify-rust's async methods
    /// raise on a dbus-rs handle, as `unimplemented!` words it.
    #[test]
    fn the_refusal_is_notify_rusts_panic_text() {
        let panic = std::panic::catch_unwind(|| {
            unimplemented!("async methods are not supported with the `dbus` backend")
        })
        .expect_err("unimplemented! panics");
        assert_eq!(crate::panic_of(&panic).0, DBUS_ASYNC);
    }
}
