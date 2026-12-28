// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! Refuses a spec whose `include` nodes lead back to a file already being
//! read.
//!
//! usage-lib reads an included file with no check for a cycle
//! (`src/spec/mod.rs:902-940`; its cycle check covers a flagset's `use`
//! alone, `src/spec/flagset.rs:269-288`), so a file that includes itself,
//! directly or through others, recurses until the stack ends, and no stack
//! is large enough. Before each read, this walks the includes the way
//! usage-lib will: the same files, in the same order, resolved by the same
//! rules. It follows nothing usage-lib would not and reads nothing it would
//! not reach, as far as a file's `include` nodes go: a failure it meets
//! (a file that will not read or parse, an `include` with no usable path)
//! ends the walk, since usage-lib raises that failure at that point and
//! reads no further.
//!
//! The walk keeps its own stack of files, not Rust's, so a long chain of
//! includes cannot overflow it. A file is told by its canonical path, since
//! usage-lib joins each path as written (`./a`, then `././a`) and the same
//! file is never spelled twice alike.
//!
//! The walk follows `include` nodes alone, and usage-lib rejects some other
//! nodes (an unknown node, a malformed `arg`) before it reaches a later
//! `include`. So a file with such a node above an include that leads to a
//! cycle raises `ArgumentError` where usage-lib would have raised its error
//! for the node. Matching that would copy usage-lib's validation of every
//! node into the gem.

use std::collections::{HashMap, HashSet};
use std::fs;
use std::path::{Component, Path, PathBuf, Prefix};

use usage::kdl::KdlDocument;

use crate::failure::Failure;

/// An environment an include path is expanded with.
pub type Env = HashMap<String, String>;

/// Where a read begins, as each entry point of `Spec` gives it.
pub enum Root<'a> {
    /// `Spec::parse_file`: the file, whose spec is its `#USAGE` comments
    /// when it opens with a shebang and has any, and the whole file else.
    File(&'a Path),
    /// `Spec::parse_script`: the file's `#USAGE` comments, always.
    Script(&'a Path),
    /// A spec's text that came from `file`, which relative includes resolve
    /// against: `Spec::parse_str_with_path`, with and without an environment,
    /// and `FromStr` and `parse_spec` with `file` empty.
    Text { text: &'a str, file: &'a Path },
    /// `Spec::parse_script_str`: the `#USAGE` comments of the text, with no
    /// file to resolve a relative include against.
    ScriptText(&'a str),
}

/// What usage-lib reads for the root, and the file its includes resolve
/// against. The root's own canonical path is in `id` when it is a file.
struct Frame {
    name: PathBuf,
    id: Option<PathBuf>,
    includes: Vec<PathBuf>,
    /// Whether usage-lib fails after the last of `includes`, so no later
    /// include of an outer file is read.
    fails: bool,
    next: usize,
}

/// Refuses the includes of `root` that lead back to a file they have begun to
/// read.
///
/// The refusal is an `ArgumentError` naming the files in the cycle. `env` is
/// what `Spec::parse_str_with_path_and_env` expands an include path with;
/// included files inherit it.
///
/// # Errors
///
/// The `ArgumentError` for a cycle.
pub fn refuse(root: &Root<'_>, env: Option<&Env>) -> Result<(), Failure> {
    let Some(first) = frame_of_root(root, env) else {
        return Ok(());
    };
    let mut open: HashMap<PathBuf, usize> = HashMap::new();
    let mut finished: HashSet<PathBuf> = HashSet::new();
    if let Some(id) = &first.id {
        open.insert(id.clone(), 0);
    }
    let mut stack = vec![first];
    while let Some(top) = stack.last_mut() {
        let Some(path) = top.includes.get(top.next).cloned() else {
            if top.fails {
                return Ok(());
            }
            if let Some(id) = top.id.take() {
                open.remove(&id);
                finished.insert(id);
            }
            stack.pop();
            continue;
        };
        top.next += 1;
        match kind(&path) {
            Kind::Regular => {}
            Kind::Special => continue,
            Kind::Unreadable => return Ok(()),
        }
        let Ok(id) = fs::canonicalize(&path) else {
            return Ok(());
        };
        if let Some(&at) = open.get(&id) {
            return Err(refusal(&stack[at..]));
        }
        if finished.contains(&id) {
            continue;
        }
        let Ok(full) = fs::read_to_string(&path) else {
            return Ok(());
        };
        let (includes, fails) = includes_of(&spec_text(&full), &path, env);
        open.insert(id.clone(), stack.len());
        stack.push(Frame {
            name: path,
            id: Some(id),
            includes,
            fails,
            next: 0,
        });
    }
    Ok(())
}

/// What a path is, told without opening it.
enum Kind {
    /// A file the walk can read, and usage-lib reads again after it.
    Regular,
    /// A pipe, a device, or a folder. Reading it is not repeatable, since a
    /// pipe gives its bytes to one reader, so the walk leaves it to
    /// usage-lib, and follows nothing inside it.
    Special,
    /// A path that is not there, or cannot be looked at: usage-lib raises
    /// its failure when it reaches it, and reads nothing after.
    Unreadable,
}

/// The kind of `path`. A Windows device path (`\\.\pipe\name`) is special
/// by its prefix, since looking at a named pipe connects to it, and a
/// pipe's server may take one connection.
fn kind(path: &Path) -> Kind {
    let device = matches!(
        path.components().next(),
        Some(Component::Prefix(prefix)) if matches!(prefix.kind(), Prefix::DeviceNS(_))
    );
    if device {
        return Kind::Special;
    }
    match fs::metadata(path) {
        Ok(metadata) if metadata.is_file() => Kind::Regular,
        Ok(_) => Kind::Special,
        Err(_) => Kind::Unreadable,
    }
}

/// The first frame of a walk, or `None` when the root is not a file the walk
/// can read, or usage-lib's first read of it fails, which it raises itself.
fn frame_of_root(root: &Root<'_>, env: Option<&Env>) -> Option<Frame> {
    let (name, id, text, file) = match root {
        Root::File(path) => {
            if !matches!(kind(path), Kind::Regular) {
                return None;
            }
            let full = fs::read_to_string(path).ok()?;
            (
                path.to_path_buf(),
                fs::canonicalize(path).ok(),
                spec_text(&full),
                *path,
            )
        }
        Root::Script(path) => {
            if !matches!(kind(path), Kind::Regular) {
                return None;
            }
            let full = fs::read_to_string(path).ok()?;
            (
                path.to_path_buf(),
                fs::canonicalize(path).ok(),
                usage_comments(&full),
                *path,
            )
        }
        Root::Text { text, file } => (file.to_path_buf(), None, (*text).to_owned(), *file),
        Root::ScriptText(text) => (PathBuf::new(), None, usage_comments(text), Path::new("")),
    };
    if matches!(root, Root::File(_) | Root::Script(_)) && id.is_none() {
        return None;
    }
    let (includes, fails) = includes_of(&text, file, env);
    Some(Frame {
        name,
        id,
        includes,
        fails,
        next: 0,
    })
}

/// The refusal for `cycle`, the files from the one the cycle closes on down
/// to the last, which includes the first again.
fn refusal(cycle: &[Frame]) -> Failure {
    let mut names: Vec<String> = cycle
        .iter()
        .map(|frame| frame.name.display().to_string())
        .collect();
    names.push(names[0].clone());
    Failure::argument_error(format!("include cycle: {}", names.join(" includes ")))
}

/// The paths of the `include` nodes at the top of `text`, in order, as
/// usage-lib resolves each against `file`, and whether usage-lib fails
/// after them: its parse of the text fails, or an `include` has no `file`
/// string, an undefined variable, or a relative path with nothing to be
/// relative to (`src/spec/mod.rs:902-934`).
fn includes_of(text: &str, file: &Path, env: Option<&Env>) -> (Vec<PathBuf>, bool) {
    let Ok(document) = text.parse::<KdlDocument>() else {
        return (Vec::new(), true);
    };
    let mut includes = Vec::new();
    for node in document.nodes() {
        if node.name().value() != "include" {
            continue;
        }
        // The last `file` property, since usage-lib keeps its properties in
        // a map.
        let named = node
            .entries()
            .iter()
            .rfind(|entry| entry.name().is_some_and(|name| name.value() == "file"));
        let Some(path) = named.and_then(|entry| entry.value().as_string()) else {
            return (includes, true);
        };
        let path = match env {
            Some(env) => match expand_include_env(path, env) {
                Ok(path) => path,
                Err(()) => return (includes, true),
            },
            None => path.to_owned(),
        };
        let path = Path::new(&path);
        if path.is_relative() {
            let Some(parent) = file.parent() else {
                return (includes, true);
            };
            includes.push(parent.join(path));
        } else {
            includes.push(path.to_path_buf());
        }
    }
    (includes, false)
}

// SPDX-SnippetBegin
// SPDX-SnippetCopyrightText: 2025 Jeff Dickey
// SPDX-License-Identifier: MIT
// SPDX-SnippetComment: usage-lib 7.6.0 src/spec/mod.rs:1601-1648, with the
//   error's message dropped, since the walk only needs to know it failed

/// `expand_include_env`: `$NAME`, `${NAME}`, and `$$` in an include path,
/// failing on an unterminated reference or an undefined variable.
fn expand_include_env(input: &str, env: &HashMap<String, String>) -> Result<String, ()> {
    let mut output = String::with_capacity(input.len());
    let mut chars = input.chars().peekable();
    while let Some(ch) = chars.next() {
        if ch != '$' {
            output.push(ch);
            continue;
        }
        if chars.next_if_eq(&'$').is_some() {
            output.push('$');
            continue;
        }

        let mut name = String::new();
        let (name, braced) = if chars.next_if_eq(&'{').is_some() {
            let mut closed = false;
            for ch in chars.by_ref() {
                if ch == '}' {
                    closed = true;
                    break;
                }
                name.push(ch);
            }
            if !closed {
                return Err(());
            }
            (name, true)
        } else {
            while chars
                .peek()
                .is_some_and(|ch| ch.is_ascii_alphanumeric() || *ch == '_')
            {
                name.extend(chars.next());
            }
            (name, false)
        };
        if name.is_empty() {
            output.push_str(if braced { "${}" } else { "$" });
            continue;
        }
        output.push_str(env.get(&name).ok_or(())?);
    }
    Ok(output)
}

/// `split_script` after its read (`src/spec/mod.rs:1216-1224`): the
/// `#USAGE` comments of a file that opens with a shebang and has any, else
/// the whole file.
fn spec_text(full: &str) -> String {
    if full.starts_with("#!") && full.lines().any(|line| usage_comment(line).is_some()) {
        usage_comments(full)
    } else {
        full.to_owned()
    }
}

/// `extract_usage_from_comments` (`src/spec/mod.rs:1226-1244`): the lines
/// of the first run of `#USAGE` comments, blank comments included, trimmed
/// and joined by newlines.
fn usage_comments(full: &str) -> String {
    let mut usage = Vec::new();
    let mut found = false;
    for line in full.lines() {
        if let Some(body) = usage_comment(line) {
            found = true;
            usage.push(body.trim());
        } else if found {
            if blank_comment(line) {
                continue;
            }
            break;
        }
    }
    usage.join("\n")
}

/// The rest of a line after `#USAGE`, `//USAGE`, `::USAGE`, or their
/// `[USAGE]` spellings, with one optional space before the bracket
/// (`USAGE_COMMENT`, `src/spec/mod.rs:1207-1208`).
fn usage_comment(line: &str) -> Option<&str> {
    ["#", "//", "::"].iter().find_map(|prefix| {
        let rest = line.strip_prefix(prefix)?;
        rest.strip_prefix("USAGE").or_else(|| {
            rest.strip_prefix(' ')
                .unwrap_or(rest)
                .strip_prefix("[USAGE]")
        })
    })
}

/// A comment marker and nothing but white space after it
/// (`BLANK_COMMENT`, `src/spec/mod.rs:1214`).
fn blank_comment(line: &str) -> bool {
    ["#", "//", "::"].iter().any(|prefix| {
        line.strip_prefix(prefix)
            .is_some_and(|rest| rest.chars().all(char::is_whitespace))
    })
}

// SPDX-SnippetEnd

#[cfg(test)]
mod tests {
    use super::*;

    fn env(pairs: &[(&str, &str)]) -> HashMap<String, String> {
        pairs
            .iter()
            .map(|(name, value)| ((*name).to_owned(), (*value).to_owned()))
            .collect()
    }

    // SPDX-SnippetBegin
    // SPDX-SnippetCopyrightText: 2025 Jeff Dickey
    // SPDX-License-Identifier: MIT
    // SPDX-SnippetComment: usage-lib 7.6.0 src/spec/mod.rs:2188-2198

    #[test]
    fn include_environment_expansion_supports_braces_and_literal_dollars() {
        let env = env(&[("ROOT", "/opt/tool")]);

        assert_eq!(
            expand_include_env("$ROOT/${ROOT}/$$ROOT/assets/${}", &env),
            Ok("/opt/tool//opt/tool/$ROOT/assets/${}".to_owned())
        );
        assert!(expand_include_env("${ROOT", &env).is_err());
    }

    // SPDX-SnippetEnd

    #[test]
    fn a_folder_and_a_missing_path_are_not_files_the_walk_reads() {
        assert!(matches!(kind(&std::env::temp_dir()), Kind::Special));
        assert!(matches!(kind(&here().join("gone")), Kind::Unreadable));
    }

    #[cfg(windows)]
    #[test]
    fn a_windows_device_path_is_special_without_a_look() {
        assert!(matches!(kind(Path::new(r"\\.\pipe\none")), Kind::Special));
    }

    #[test]
    fn an_undefined_variable_fails_the_expansion() {
        assert!(expand_include_env("$GONE/x", &env(&[])).is_err());
    }

    /// A directory, absolute on every system.
    fn here() -> PathBuf {
        std::env::temp_dir().join("include_cycle")
    }

    /// `path` as a KDL string's contents.
    fn quoted(path: &Path) -> String {
        path.display().to_string().replace('\\', "\\\\")
    }

    #[test]
    fn includes_are_listed_in_order_and_resolved_against_the_file() {
        let elsewhere = here().join("elsewhere").join("c.kdl");
        let text = format!(
            "bin \"a\"\ninclude file=\"./b.kdl\"\ncmd \"c\" {{\n  include file=\"nested.kdl\"\n}}\ninclude file=\"{}\"\n",
            quoted(&elsewhere)
        );
        let (includes, fails) = includes_of(&text, &here().join("a.kdl"), None);

        assert_eq!(includes, vec![here().join("b.kdl"), elsewhere]);
        assert!(!fails);
    }

    #[test]
    fn the_last_file_property_is_the_one_read() {
        let text = format!(
            "include file=\"{}\" file=\"{}\"\n",
            quoted(&here().join("x")),
            quoted(&here().join("y"))
        );

        assert_eq!(
            includes_of(&text, Path::new(""), None).0,
            vec![here().join("y")]
        );
    }

    #[test]
    fn an_include_that_fails_ends_the_list_there() {
        let one = quoted(&here().join("one"));
        let two = quoted(&here().join("two"));

        let text = format!("include file=\"{one}\"\ninclude\ninclude file=\"{two}\"\n");
        let (includes, fails) = includes_of(&text, Path::new(""), None);

        assert_eq!(includes, vec![here().join("one")]);
        assert!(fails);

        let text = format!("include file=\"{one}\"\ninclude file=5\n");
        let (includes, fails) = includes_of(&text, Path::new(""), None);

        assert_eq!(includes, vec![here().join("one")]);
        assert!(fails);
    }

    #[test]
    fn a_relative_include_with_no_file_to_be_relative_to_fails() {
        let (includes, fails) = includes_of("include file=\"./x\"\n", Path::new(""), None);

        assert_eq!(includes, Vec::<PathBuf>::new());
        assert!(fails);
    }

    #[test]
    fn an_include_path_is_expanded_only_with_an_environment() {
        let text = "include file=\"$ROOT/x\"\n";
        let file = here().join("a.kdl");
        let root = here().join("root");
        let with = env(&[("ROOT", &root.display().to_string())]);

        assert_eq!(
            includes_of(text, &file, Some(&with)).0,
            vec![root.join("x")]
        );
        assert_eq!(
            includes_of(text, &file, None).0,
            vec![here().join("$ROOT").join("x")]
        );
        assert!(includes_of(text, &file, Some(&env(&[]))).1);
    }

    #[test]
    fn text_that_does_not_parse_has_no_includes_and_fails() {
        assert_eq!(
            includes_of("include file=\"/x\n", Path::new(""), None),
            (Vec::new(), true)
        );
    }

    #[test]
    fn a_script_is_read_by_its_usage_comments() {
        let script =
            "#!/bin/sh\n#USAGE bin \"a\"\n# [USAGE] flag \"-f\"\n//\n#\nset -e\n#USAGE no\n";

        assert_eq!(usage_comments(script), "bin \"a\"\nflag \"-f\"");
        assert_eq!(spec_text(script), usage_comments(script));
        assert_eq!(spec_text("bin \"a\"\n"), "bin \"a\"\n");
        assert_eq!(
            spec_text("#!/bin/sh\nbin \"a\"\n"),
            "#!/bin/sh\nbin \"a\"\n"
        );
    }
}
