// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The shapes of image that arboard takes without panicking on each system.

/// Whether the PNG encoder arboard calls on Linux and Windows takes an RGBA
/// buffer of `len` bytes as a `width` by `height` image without panicking.
///
/// arboard hands the encoder each dimension as `as u32`
/// (`src/platform/linux/mod.rs:38-46`, `src/platform/windows.rs:132-144`),
/// and the encoder asserts the byte count against four bytes per pixel of
/// those truncated sizes (image 0.25.10 `src/codecs/png.rs:740-746`,
/// `src/color.rs:284-288`), a panic when they differ. It returns an error
/// for a zero dimension, which arboard raises as `ConversionFailure`, and on
/// Linux arboard refuses an empty buffer or a zero dimension itself
/// (`src/platform/linux/mod.rs:33-35`), so those reach arboard.
///
/// This function and its three tests come from Tokra's `tokra_clipboard`
/// binding.
#[must_use]
pub const fn png_encoder_takes(len: usize, width: usize, height: usize) -> bool {
    // `as u32` keeps the low 32 bits, which the mask does in `u64`.
    let row = (width as u64 & 0xFFFF_FFFF) * 4;
    len as u64 == row.saturating_mul(height as u64 & 0xFFFF_FFFF)
}

/// Whether arboard's Windows clipboard code takes an RGBA buffer of `len`
/// bytes as a `width` by `height` image as it is given, which holds for
/// sizes below 2**32 with exactly four bytes per pixel.
///
/// `add_cf_dibv5`
/// counts in `usize`, where the PNG step counts the low 32 bits
/// (`png_encoder_takes`): `flip_v` allocates a `width * 4` row
/// (`src/platform/windows.rs:273-274`) and slices `height` rows of it from
/// the buffer (`windows.rs:276-287`). At or above 2**32, a run of arboard
/// 3.7.0 alone wrote the narrower image its PNG step sees (one row), or
/// panicked (two rows or more, `windows.rs:284` and the slices), or
/// allocated a row that may abort the process, where Ruby cannot rescue it,
/// depending on the machine's memory, so those sizes are refused.
#[must_use]
pub const fn dibv5_takes(len: usize, width: usize, height: usize) -> bool {
    const LIMIT: usize = 1 << 32;
    if width as u64 >= LIMIT as u64 || height as u64 >= LIMIT as u64 {
        return false;
    }
    len == width.saturating_mul(height).saturating_mul(4)
}

/// Whether arboard can take an RGBA buffer of `len` bytes as a `width` by
/// `height` image on macOS without panicking.
///
/// It does where the buffer is not empty, since
/// arboard unwraps `CGDataProviderCreateWithData`, which fails for one
/// (arboard `src/platform/osx.rs:58-69`), and `width * 4 * height` fits in a
/// `usize`, since arboard computes `4 * width` unchecked (`osx.rs:86`).
/// arboard refuses a short buffer or a zero dimension itself, with
/// `ConversionFailure` when `CGImageCreate` fails (`osx.rs:80-95`), and draws
/// a longer buffer from its first bytes.
#[must_use]
pub const fn is_drawable_by_core_graphics(len: usize, width: usize, height: usize) -> bool {
    len != 0
        && match width.checked_mul(4) {
            Some(row) => row.checked_mul(height).is_some(),
            None => false,
        }
}

/// Whether this platform's arboard can take an RGBA buffer of `len` bytes
/// as a `width` by `height` image without panicking.
#[cfg(all(not(target_os = "macos"), not(windows)))]
#[must_use]
pub const fn arboard_can_draw(len: usize, width: usize, height: usize) -> bool {
    png_encoder_takes(len, width, height)
}

/// Whether this platform's arboard can take an RGBA buffer of `len` bytes
/// as a `width` by `height` image without panicking.
#[cfg(windows)]
#[must_use]
pub const fn arboard_can_draw(len: usize, width: usize, height: usize) -> bool {
    png_encoder_takes(len, width, height) && dibv5_takes(len, width, height)
}

/// Whether this platform's arboard can take an RGBA buffer of `len` bytes
/// as a `width` by `height` image without panicking.
#[cfg(target_os = "macos")]
#[must_use]
pub const fn arboard_can_draw(len: usize, width: usize, height: usize) -> bool {
    is_drawable_by_core_graphics(len, width, height)
}

#[cfg(test)]
mod tests {
    use super::{dibv5_takes, is_drawable_by_core_graphics, png_encoder_takes};
    #[cfg(not(target_os = "macos"))]
    use crate::tests::panic_text;

    // The three png_encoder_takes tests come from Tokra, with the function
    // they test.
    #[test]
    fn accepts_four_bytes_per_pixel() {
        assert!(png_encoder_takes(8, 2, 1));
        assert!(png_encoder_takes(8, 1, 2));
        assert!(png_encoder_takes(24, 3, 2));
    }

    #[test]
    fn accepts_no_bytes_for_a_zero_dimension_and_rejects_any_other_count() {
        assert!(png_encoder_takes(0, 0, 0));
        assert!(png_encoder_takes(0, 0, 5));
        assert!(png_encoder_takes(0, 5, 0));
        assert!(!png_encoder_takes(4, 0, 1));
        assert!(!png_encoder_takes(4, 1, 0));
        assert!(!png_encoder_takes(0, 1, 1));
    }

    #[test]
    fn rejects_mismatched_byte_counts() {
        assert!(!png_encoder_takes(7, 2, 1));
        assert!(!png_encoder_takes(9, 2, 1));
        assert!(!png_encoder_takes(4, usize::MAX, 2));
    }

    /// Below 2**32 arboard writes the image it is given, and at or above it
    /// writes another image, panics, or may abort (runs of arboard 3.7.0
    /// alone on Windows, release and debug builds).
    #[test]
    fn dibv5_takes_the_exact_byte_count_of_sizes_below_2_pow_32() {
        assert!(dibv5_takes(8, 2, 1));
        assert!(dibv5_takes(16, 2, 2));
        assert!(dibv5_takes(0, 0, 5));
        assert!(!dibv5_takes(4, 2, 1));
        assert!(!dibv5_takes(12, 2, 1));
        assert!(!dibv5_takes(8, 2, 2));
        assert!(!dibv5_takes(4, usize::MAX, 2));
        #[cfg(target_pointer_width = "64")]
        {
            let below = (1 << 32) - 1;
            assert!(dibv5_takes(below * 4, below, 1));
            assert!(dibv5_takes(below * 4, 1, below));
            // The PNG step takes each of these, and arboard then writes the
            // 2 by 1 image, panics, or aborts.
            assert!(png_encoder_takes(8, (1 << 32) + 2, 1));
            assert!(!dibv5_takes(8, (1 << 32) + 2, 1));
            assert!(!dibv5_takes(8, (1 << 33) + 2, 1));
            assert!(!dibv5_takes(0, 1 << 32, 1));
            assert!(!dibv5_takes(0, 1, 1 << 32));
            assert!(!dibv5_takes(0, (1 << 32) + 2, 1 << 32));
            assert!(!dibv5_takes(16, (1 << 32) + 2, 2));
            assert!(!dibv5_takes(8, 2, (1 << 32) + 1));
            assert!(!dibv5_takes(4, (1 << 32) + 1, (1 << 32) + 1));
            assert!(!dibv5_takes(8, (1 << 46) + 2, 1));
            assert!(!dibv5_takes(8, (1 << 62) + 2, 1));
        }
    }

    // No test drives arboard's real macOS panic, as
    // `refused_images_are_ones_arboards_png_encoder_panics_on` does the PNG
    // encoder's: driving it through a real clipboard in the test process
    // crashed CI's macOS runner with SIGSEGV, for a reason not established.
    // Both panics come from `image_from_pixels` (`src/platform/osx.rs:58-69`,
    // `:86`), outside any autorelease pool.
    #[test]
    fn core_graphics_takes_any_non_empty_buffer_whose_size_fits() {
        assert!(is_drawable_by_core_graphics(8, 2, 1));
        assert!(is_drawable_by_core_graphics(12, 2, 1));
        assert!(is_drawable_by_core_graphics(5, 1, 1));
        assert!(is_drawable_by_core_graphics(4, 2, 1));
        assert!(is_drawable_by_core_graphics(4, 0, 1));
        assert!(is_drawable_by_core_graphics(4, 1, 0));
    }

    #[test]
    fn core_graphics_rejects_empty_bytes_and_overflowing_sizes() {
        assert!(!is_drawable_by_core_graphics(0, 0, 0));
        assert!(!is_drawable_by_core_graphics(0, 1, 1));
        assert!(!is_drawable_by_core_graphics(4, usize::MAX / 4 + 1, 1));
        assert!(!is_drawable_by_core_graphics(4, usize::MAX / 4, 2));
        assert!(is_drawable_by_core_graphics(4, usize::MAX / 4, 1));
    }

    /// The shapes the guard refuses on Linux and Windows are the ones the
    /// PNG encoder arboard calls there panics on (image 0.25.10
    /// `src/codecs/png.rs:740-746`, from arboard
    /// `src/platform/linux/mod.rs:38-46` and `src/platform/windows.rs:132-144`),
    /// and a shape it takes without panicking, such as an empty zero-size
    /// image, which it refuses with an error, reaches arboard. arboard hands
    /// the encoder each dimension as `as u32`, so the encoder counts in the
    /// truncated size, and so does this predicate.
    #[cfg(not(target_os = "macos"))]
    #[test]
    fn refused_images_are_ones_arboards_png_encoder_panics_on() {
        use image::ImageEncoder as _;
        let low32 = |size: usize| u32::try_from(size & 0xFFFF_FFFF).expect("masked to 32 bits");
        let encode = |len: usize, width: usize, height: usize| {
            panic_text(|| {
                let mut png = Vec::new();
                image::codecs::png::PngEncoder::new(&mut png).write_image(
                    &vec![0; len],
                    low32(width),
                    low32(height),
                    image::ExtendedColorType::Rgba8,
                )
            })
        };
        let mut refused = vec![(4, 2, 1), (12, 2, 1), (5, 1, 1), (4, 0, 1), (4, 1, 0)];
        let mut taken = vec![(0, 0, 0), (0, 0, 1), (0, 1, 0), (8, 2, 1)];
        #[cfg(target_pointer_width = "64")]
        {
            // A dimension past u32::MAX counts as its low 32 bits.
            let wide = (1_usize << 32) + 2;
            refused.extend([(4, wide, 1), (8, wide, 2), (4, 1 << 32, 1), (4, 1, 1 << 32)]);
            taken.extend([(8, wide, 1), (8, 1, wide), (0, 1 << 32, 1)]);
        }
        for (len, width, height) in refused {
            assert!(!png_encoder_takes(len, width, height));
            let (width, height) = (low32(width), low32(height));
            let expected = u64::from(width) * u64::from(height) * 4;
            assert_eq!(
                encode(len, width as usize, height as usize),
                Some(format!(
                    "assertion `left == right` failed: Invalid buffer length: expected {expected} got {len} for {width}x{height} image\n  left: {expected}\n right: {len}"
                ))
            );
        }
        for (len, width, height) in taken {
            assert!(png_encoder_takes(len, width, height));
            assert_eq!(encode(len, width, height), None);
        }
    }
}
