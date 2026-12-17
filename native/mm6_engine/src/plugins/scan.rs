//! Finding installed plugins.
//!
//! To learn what is in a plugin file, its code has to run. A broken one
//! may crash or hang, so every file is opened in a process of its own: the
//! app's program started again with [`SCAN_FLAG`] (`windows/runner/
//! main.cpp` hands it to [`mm6_scan_plugin`] before any window is made).
//! The child writes what it found to a text file and ends.

use std::collections::HashSet;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::time::{Duration, Instant};

use super::modules::{format_of, read};
use super::vst3::binary;
use super::{Format, PluginInfo};

/// First argument of the child process; then the plugin file and the file
/// for the answer.
pub const SCAN_FLAG: &str = "--mm6-scan-plugin";
/// A plugin that takes longer than this to say its name hangs.
const LIMIT: Duration = Duration::from_secs(40);
/// Folders inside folders.
const DEPTH: usize = 8;

/// A plugin file on disk.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct PluginFile {
    pub format: Format,
    pub path: String,
    /// Size and time of the last change: a file that still has both was
    /// scanned before.
    pub size: u64,
    pub modified: u64,
}

/// The folders plugins are installed in (they need not exist). VST2 never
/// had one of its own, so these are the usual ones.
pub fn standard_folders() -> Vec<PathBuf> {
    let mut out: Vec<PathBuf> = Vec::new();
    let mut add = |p: PathBuf| {
        if !out.contains(&p) {
            out.push(p);
        }
    };
    if let Some(list) = std::env::var_os("CLAP_PATH") {
        std::env::split_paths(&list).filter(|p| !p.as_os_str().is_empty()).for_each(&mut add);
    }
    let var = |n: &str| std::env::var_os(n).map(PathBuf::from);
    if cfg!(windows) {
        if let Some(p) = var("CommonProgramFiles") {
            for f in ["CLAP", "VST3", "VST2", "Steinberg\\VST2"] {
                add(p.join(f));
            }
        }
        if let Some(p) = var("LOCALAPPDATA") {
            for f in ["CLAP", "VST3", "VST2"] {
                add(p.join("Programs").join("Common").join(f));
            }
        }
        if let Some(p) = var("ProgramFiles") {
            for f in ["VSTPlugins", "VST Plugins", "VstPlugins64", "Steinberg\\VSTPlugins"] {
                add(p.join(f));
            }
        }
    } else if let Some(home) = var("HOME") {
        if cfg!(target_os = "macos") {
            add(home.join("Library/Audio/Plug-Ins/CLAP"));
            add(PathBuf::from("/Library/Audio/Plug-Ins/CLAP"));
        } else {
            add(home.join(".clap"));
            add(PathBuf::from("/usr/lib/clap"));
        }
    }
    out
}

/// Every plugin file in `folders` and the folders inside them. A plugin
/// file itself may be named too.
pub fn find(folders: &[PathBuf]) -> Vec<PluginFile> {
    let mut out: Vec<PluginFile> = Vec::new();
    let mut seen = HashSet::new();
    for f in folders {
        match std::fs::metadata(f).ok().and_then(|m| examine(f, &m)) {
            Some(file) => out.push(file),
            None => walk(f, 0, &mut seen, &mut out),
        }
    }
    out.sort_by(|a, b| a.path.cmp(&b.path));
    out.dedup_by(|a, b| a.path == b.path);
    out
}

fn walk(dir: &Path, depth: usize, seen: &mut HashSet<PathBuf>, out: &mut Vec<PluginFile>) {
    // Links may lead in circles.
    if depth > DEPTH || !dir.canonicalize().is_ok_and(|real| seen.insert(real)) {
        return;
    }
    let Ok(entries) = std::fs::read_dir(dir) else { return };
    for e in entries.flatten() {
        let path = e.path();
        let Ok(meta) = std::fs::metadata(&path) else { continue };
        if let Some(f) = examine(&path, &meta) {
            out.push(f);
        } else if meta.is_dir() {
            walk(&path, depth + 1, seen, out);
        }
    }
}

/// The plugin file at `path`, if it is one.
fn examine(path: &Path, meta: &std::fs::Metadata) -> Option<PluginFile> {
    let name = path.to_string_lossy().into_owned();
    let format = format_of(&name)?;
    let mut meta = meta.clone();
    if meta.is_dir() {
        // A VST3 plugin may be a folder (and on the Mac any plugin is one);
        // what counts is the program inside.
        match format {
            Format::Vst3 => meta = std::fs::metadata(binary(&name)?).ok()?,
            Format::Clap if cfg!(target_os = "macos") => {}
            _ => return None,
        }
    }
    let modified = meta.modified().ok().and_then(|t| t.duration_since(std::time::UNIX_EPOCH).ok()).map_or(0, |d| d.as_secs());
    Some(PluginFile { format, path: name, size: meta.len(), modified })
}

/// How to start the child process.
#[derive(Clone, Debug)]
pub struct Scanner {
    pub program: PathBuf,
    /// Arguments before the plugin file and the answer file.
    pub args: Vec<String>,
    pub limit: Duration,
}

impl Scanner {
    /// The app's own program.
    pub fn of_app() -> anyhow::Result<Self> {
        Ok(Self { program: std::env::current_exe()?, args: vec![SCAN_FLAG.into()], limit: LIMIT })
    }

    /// What is in `path`; an error when the file holds no plugins or its
    /// code crashed or hung.
    pub fn scan(&self, path: &str) -> anyhow::Result<Vec<PluginInfo>> {
        let answer = Answer::new()?;
        let mut cmd = Command::new(&self.program);
        cmd.args(&self.args).arg(path).arg(&answer.0).stdin(Stdio::null()).stdout(Stdio::null()).stderr(Stdio::null());
        #[cfg(windows)]
        {
            use std::os::windows::process::CommandExt;
            cmd.creation_flags(windows_sys::Win32::System::Threading::CREATE_NO_WINDOW);
        }
        let mut child = cmd.spawn()?;
        let until = Instant::now() + self.limit;
        let status = loop {
            if let Some(s) = child.try_wait()? {
                break s;
            }
            if Instant::now() > until {
                let _ = child.kill();
                let _ = child.wait();
                anyhow::bail!("it did not answer");
            }
            std::thread::sleep(Duration::from_millis(10));
        };
        let text = std::fs::read_to_string(&answer.0).unwrap_or_default();
        anyhow::ensure!(status.success() && text.ends_with(END), "it crashed while it was examined");
        decode(text.trim_end_matches(END))
    }
}

/// The file for the child's answer; deleted when done.
struct Answer(PathBuf);

impl Answer {
    fn new() -> anyhow::Result<Self> {
        use std::sync::atomic::{AtomicU32, Ordering};
        static NEXT: AtomicU32 = AtomicU32::new(0);
        let name = format!("mm6_scan_{}_{}.txt", std::process::id(), NEXT.fetch_add(1, Ordering::Relaxed));
        Ok(Self(std::env::temp_dir().join(name)))
    }
}

impl Drop for Answer {
    fn drop(&mut self) {
        let _ = std::fs::remove_file(&self.0);
    }
}

const END: &str = "end\n";

fn escape(s: &str) -> String {
    s.replace('\\', "\\\\").replace('\t', "\\t").replace('\n', "\\n").replace('\r', "\\r")
}

fn unescape(s: &str) -> String {
    let mut out = String::with_capacity(s.len());
    let mut it = s.chars();
    while let Some(c) = it.next() {
        if c != '\\' {
            out.push(c);
            continue;
        }
        match it.next() {
            Some('t') => out.push('\t'),
            Some('n') => out.push('\n'),
            Some('r') => out.push('\r'),
            Some(x) => out.push(x),
            None => {}
        }
    }
    out
}

/// One line per plugin: `plugin`, then its facts separated by tabs.
fn encode(result: &anyhow::Result<Vec<PluginInfo>>) -> String {
    let mut out = String::new();
    match result {
        Ok(list) => {
            for p in list {
                let flag = |b: bool| if b { "1" } else { "0" }.to_owned();
                let mut fields = vec!["plugin".to_owned(), escape(&p.id), escape(&p.name), escape(&p.vendor), escape(&p.version), flag(p.instrument), flag(p.effect)];
                fields.extend(p.features.iter().map(|f| escape(f)));
                out.push_str(&fields.join("\t"));
                out.push('\n');
            }
        }
        Err(e) => {
            out.push_str("error\t");
            out.push_str(&escape(&e.to_string()));
            out.push('\n');
        }
    }
    out.push_str(END);
    out
}

fn decode(text: &str) -> anyhow::Result<Vec<PluginInfo>> {
    let mut list = Vec::new();
    for line in text.lines() {
        let fields: Vec<String> = line.split('\t').map(unescape).collect();
        match fields[0].as_str() {
            "error" => anyhow::bail!("{}", fields.get(1).map_or("", |s| s.as_str())),
            "plugin" if fields.len() >= 7 => list.push(PluginInfo {
                id: fields[1].clone(),
                name: fields[2].clone(),
                vendor: fields[3].clone(),
                version: fields[4].clone(),
                instrument: fields[5] == "1",
                effect: fields[6] == "1",
                features: fields[7..].to_vec(),
            }),
            _ => {}
        }
    }
    Ok(list)
}

/// The child's work: examines `path` and writes the answer.
pub fn run_child(path: &str, answer: &Path) -> std::io::Result<()> {
    #[cfg(windows)]
    // SAFETY: affects this process only: a crash ends it without a dialog.
    unsafe {
        use windows_sys::Win32::System::Diagnostics::Debug::{SetErrorMode, SEM_FAILCRITICALERRORS, SEM_NOGPFAULTERRORBOX, SEM_NOOPENFILEERRORBOX};
        SetErrorMode(SEM_FAILCRITICALERRORS | SEM_NOGPFAULTERRORBOX | SEM_NOOPENFILEERRORBOX);
    }
    std::fs::write(answer, encode(&read(path)))
}

/// What the app's program calls when it was started with [`SCAN_FLAG`].
/// Both arguments are zero-terminated UTF-16. Returns the exit code.
///
/// # Safety
/// The pointers are null or lead to zero-terminated strings.
#[cfg(windows)]
#[no_mangle]
pub unsafe extern "C" fn mm6_scan_plugin(path: *const u16, answer: *const u16) -> i32 {
    // SAFETY (caller): see above.
    let read = |p: *const u16| unsafe {
        if p.is_null() {
            return None;
        }
        let n = (0..32_768).find(|i| *p.add(*i) == 0)?;
        String::from_utf16(std::slice::from_raw_parts(p, n)).ok()
    };
    match (read(path), read(answer)) {
        (Some(p), Some(a)) => run_child(&p, Path::new(&a)).map_or(3, |_| 0),
        _ => 2,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn info(id: &str) -> PluginInfo {
        PluginInfo {
            id: id.into(),
            name: "Tab\there \\ سلام".into(),
            vendor: "Line\nbreak".into(),
            version: "1.2".into(),
            instrument: false,
            effect: true,
            features: vec!["reverb".into(), "stereo".into()],
        }
    }

    #[test]
    fn answers_survive_the_file() {
        let list = vec![info("a"), PluginInfo { features: vec![], instrument: true, ..info("b") }];
        let text = encode(&Ok(list.clone()));
        assert!(text.ends_with(END));
        assert_eq!(decode(text.trim_end_matches(END)).unwrap(), list);
        let text = encode(&Err(anyhow::anyhow!("no\tgood")));
        assert_eq!(decode(text.trim_end_matches(END)).unwrap_err().to_string(), "no\tgood");
    }

    #[test]
    fn finds_plugin_files_in_folders_below() {
        let dir = std::env::temp_dir().join(format!("mm6_find_{}", std::process::id()));
        let deep = dir.join("Maker").join("Bundle");
        std::fs::create_dir_all(&deep).unwrap();
        std::fs::write(dir.join("b.clap"), b"x").unwrap();
        std::fs::write(deep.join("a.CLAP"), b"xyz").unwrap();
        std::fs::write(deep.join("readme.txt"), b"x").unwrap();
        std::fs::write(deep.join("helper.dll"), b"MZ, but not a plugin").unwrap();
        // A bundle is one plugin, not a folder of plugins.
        let inside = deep.join("c.vst3").join("Contents").join("x86_64-win");
        std::fs::create_dir_all(&inside).unwrap();
        std::fs::write(inside.join("c.vst3"), b"12345").unwrap();
        // One for other systems only.
        std::fs::create_dir_all(dir.join("mac.vst3").join("Contents").join("MacOS")).unwrap();
        let found = find(&[dir.clone(), dir.join("Maker"), dir.join("not there")]);
        std::fs::remove_dir_all(&dir).ok();
        let names: Vec<_> = found.iter().map(|f| Path::new(&f.path).file_name().unwrap().to_string_lossy().into_owned()).collect();
        assert_eq!(names, ["a.CLAP", "c.vst3", "b.clap"], "each once, sorted by path");
        assert_eq!((found[1].format, found[1].size), (Format::Vst3, 5));
        assert_eq!(found[0].size, 3);
        assert!(found[0].modified > 0);
    }

    #[test]
    fn standard_folders_follow_the_environment() {
        let all = standard_folders();
        if cfg!(windows) {
            assert!(all.iter().any(|p| p.ends_with("Common Files\\CLAP")), "{all:?}");
        }
        assert!(all.iter().all(|p| p.is_absolute()));
    }
}
