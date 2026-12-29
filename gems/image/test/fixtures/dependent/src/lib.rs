// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The extension `test/test_sharing.rb` builds. Ruby calls `Init_dependent`
//! when it loads it, which writes an image in each format, reads each back,
//! and reads a DDS image, with code the extension imports from the shared
//! libraries by name. It defines `FerroImageDependent` with what it did.

use std::hint::black_box;
use std::io::Cursor;
use std::os::raw::c_ulonglong;

// rustc links a crate only where the code names it, so naming the dylib
// crates is what makes rustc take rb-sys and image from the shared
// libraries.
use ferro_image_dylib as _;
use ferro_rb_sys_dylib as _;
use image::codecs::dds::DdsDecoder;
use image::{DynamicImage, ImageDecoder, ImageFormat};
use rb_sys::{rb_define_const, rb_define_module, rb_utf8_str_new, ruby_abi_version};

/// A 4 by 4 image in the color type that `format`'s encoder takes.
fn sample(format: ImageFormat) -> DynamicImage {
    let image = DynamicImage::new_rgba8(4, 4);
    match format {
        ImageFormat::Jpeg => image.to_rgb8().into(),
        ImageFormat::Farbfeld => image.to_rgba16().into(),
        ImageFormat::Hdr => image.to_rgb32f().into(),
        ImageFormat::OpenExr => image.to_rgba32f().into(),
        _ => image,
    }
}

/// A DDS file of one 4 by 4 DXT1 block: the magic number, the 124-byte
/// header with its size, flags, height, and width, a 32-byte pixel format
/// that names DXT1, and the block's 8 bytes.
fn dds() -> Vec<u8> {
    let mut file = b"DDS ".to_vec();
    for word in [124_u32, 0x1007, 4, 4, 8, 0, 0] {
        file.extend(word.to_le_bytes());
    }
    file.extend([0; 44]);
    for word in [32_u32, 0x4] {
        file.extend(word.to_le_bytes());
    }
    file.extend(b"DXT1");
    file.extend([0; 20]);
    for word in [0x1000_u32, 0, 0, 0, 0] {
        file.extend(word.to_le_bytes());
    }
    file.extend([0; 8]);
    file
}

/// What the extension wrote and read, as `test/test_sharing.rb` expects it.
fn exercise() -> String {
    let (mut wrote, mut read) = (Vec::new(), Vec::new());
    for format in ImageFormat::all() {
        let mut file = Cursor::new(Vec::new());
        if sample(format).write_to(&mut file, format).is_err() {
            continue;
        }
        wrote.push(format!("{format:?}"));
        let back = image::load_from_memory_with_format(file.get_ref(), format);
        if back.is_ok_and(|image| image.width() == 4 && image.height() == 4) {
            read.push(format!("{format:?}"));
        }
    }
    let dds = DdsDecoder::new(Cursor::new(dds())).map_or_else(
        |error| error.to_string(),
        |decoder| {
            let (width, height) = decoder.dimensions();
            format!("{width}x{height}")
        },
    );
    format!(
        "wrote {}; read {}; dds {dds}",
        wrote.join(","),
        read.join(",")
    )
}

/// What Ruby calls once it has loaded the extension.
#[allow(non_snake_case)]
#[unsafe(no_mangle)]
pub extern "C" fn Init_dependent() {
    // Ruby 4.1.0-preview1 looks ruby_abi_version up through the extension's
    // handle, and rb-sys's library defines it. On Linux the extension
    // depends on that library only where it refers to one of its symbols
    // (gems/rb_sys/docs/contributors/design.md, "How the libraries are
    // linked").
    black_box(ruby_abi_version as extern "C" fn() -> c_ulonglong);
    let answers = exercise();
    // SAFETY: Ruby calls Init_dependent as it loads the extension, on the
    // thread that holds the GVL, each name is a NUL-terminated C string, and
    // the pointer and length are those of a live UTF-8 str, which Ruby
    // copies (Ruby 4.1.0-preview1's doc/extension.rdoc, "Write the C Code").
    unsafe {
        let module = rb_define_module(c"FerroImageDependent".as_ptr());
        let string = rb_utf8_str_new(
            answers.as_ptr().cast(),
            answers.len().try_into().unwrap_or(0),
        );
        rb_define_const(module, c"ANSWERS".as_ptr(), string);
    }
}
