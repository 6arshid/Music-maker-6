//! Plugins made by others (see `crate::plugins`): finding them, their
//! state in the project, their parameters and their windows.
//!
//! Everything that waits for the plugin thread is asynchronous here: a
//! plugin window talks to the app's window thread, which must not be
//! waiting for the plugin at that moment.

use std::path::PathBuf;

use crate::controller;
use crate::frb_generated::StreamSink;
use crate::fx;
use crate::plugins::host::{EventKind, Status, Trouble};
use crate::plugins::scan::{self, Scanner};
use crate::plugins::{app_window, Format, ParamInfo, PluginKey, PluginRef};

/// Which plugin: its file and its name inside the file.
#[derive(Debug, Clone, PartialEq)]
pub struct PluginRefDto {
    /// `clap`, `vst3` or `vst2`.
    pub format: String,
    pub path: String,
    pub id: String,
}

impl PluginRefDto {
    pub(crate) fn to_ref(&self) -> Option<PluginRef> {
        Some(PluginRef { format: Format::parse(&self.format)?, path: self.path.clone(), id: self.id.clone() })
    }
}

impl From<PluginRef> for PluginRefDto {
    fn from(p: PluginRef) -> Self {
        Self { format: p.format.name().to_owned(), path: p.path, id: p.id }
    }
}

/// A file that may hold plugins.
#[derive(Debug, Clone)]
pub struct PluginFileDto {
    pub format: String,
    pub path: String,
    pub size: i64,
    /// Seconds since 1970.
    pub modified: i64,
}

/// A plugin inside a file.
#[derive(Debug, Clone)]
pub struct ScannedPlugin {
    pub id: String,
    pub name: String,
    pub vendor: String,
    pub version: String,
    pub instrument: bool,
    pub effect: bool,
    pub features: Vec<String>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum PluginStatus {
    Loading,
    Ready,
    /// Not installed here.
    Missing,
    /// Brought the app down when it was started last time.
    Blocked,
    /// There, but it did not start.
    Failed,
}

/// A plugin of the project as it is now.
#[derive(Debug, Clone)]
pub struct PluginView {
    /// `fx:<effect id>` or `ch:<channel id>`.
    pub key: String,
    pub plugin: PluginRefDto,
    pub name: String,
    pub status: PluginStatus,
    /// What the plugin said when it did not start.
    pub message: String,
    /// Frames its output lags.
    pub latency: u32,
    pub has_window: bool,
    pub window_open: bool,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum PluginEventKind {
    /// Its view changed (or it is gone).
    View,
    /// Its list of parameters changed.
    Params,
    /// Many values changed at once.
    ManyValues,
    /// There is something new to save.
    Dirty,
    /// `param` has `value` now, set in the plugin's own window.
    Value,
    /// The user took hold of `param`, or let go of it.
    GestureBegin,
    GestureEnd,
    /// The space bar was pressed in the plugin's window.
    PlayPause,
}

#[derive(Debug, Clone)]
pub struct PluginEventDto {
    pub key: String,
    pub kind: PluginEventKind,
    pub param: u32,
    pub value: f64,
}

#[derive(Debug, Clone)]
pub struct PluginParam {
    pub id: u32,
    pub name: String,
    /// "Filter/Envelope", or empty.
    pub group: String,
    pub min: f64,
    pub max: f64,
    pub default_value: f64,
    pub stepped: bool,
    pub hidden: bool,
    pub read_only: bool,
    pub automatable: bool,
}

impl From<ParamInfo> for PluginParam {
    fn from(p: ParamInfo) -> Self {
        Self {
            id: p.id,
            name: p.name,
            group: p.group,
            min: p.min,
            max: p.max,
            default_value: p.default,
            stepped: p.stepped,
            hidden: p.hidden,
            read_only: p.read_only,
            automatable: p.automatable,
        }
    }
}

#[derive(Debug, Clone)]
pub struct PluginValue {
    pub id: u32,
    pub value: f64,
    /// The value as the plugin writes it.
    pub text: String,
}

/// The settings of one plugin, in the plugin's own form.
#[derive(Debug, Clone)]
pub struct PluginStateDto {
    pub key: String,
    pub state: Vec<u8>,
}

fn key(s: &str) -> anyhow::Result<PluginKey> {
    PluginKey::parse(s).ok_or_else(|| anyhow::anyhow!("not a plugin key: {s}"))
}

/// Kind code of a mixer slot that holds a plugin.
#[flutter_rust_bridge::frb(sync)]
pub fn fx_plugin_kind() -> u32 {
    fx::PLUGIN as u32
}

/// Whether this build can host plugins at all.
#[flutter_rust_bridge::frb(sync)]
pub fn plugins_supported() -> bool {
    cfg!(windows)
}

// ---- what is installed ------------------------------------------------------

/// The folders plugins are usually installed in.
#[flutter_rust_bridge::frb(sync)]
pub fn plugin_folders() -> Vec<String> {
    scan::standard_folders().into_iter().map(|p| p.to_string_lossy().into_owned()).collect()
}

/// The plugin files in `folders` and below.
pub fn find_plugins(folders: Vec<String>) -> Vec<PluginFileDto> {
    let folders: Vec<PathBuf> = folders.into_iter().map(PathBuf::from).collect();
    scan::find(&folders)
        .into_iter()
        .map(|f| PluginFileDto { format: f.format.name().to_owned(), path: f.path, size: f.size as i64, modified: f.modified as i64 })
        .collect()
}

/// Opens one plugin file in a process of its own and says what is in it.
pub fn scan_plugin(path: String) -> anyhow::Result<Vec<ScannedPlugin>> {
    Ok(Scanner::of_app()?
        .scan(&path)?
        .into_iter()
        .map(|p| ScannedPlugin {
            id: p.id,
            name: p.name,
            vendor: p.vendor,
            version: p.version,
            instrument: p.instrument,
            effect: p.effect,
            features: p.features,
        })
        .collect())
}

/// `folder`: where a note is kept about the plugin being started. Returns
/// the plugin that was being started when the app ended last time.
#[flutter_rust_bridge::frb(sync)]
pub fn configure_plugins(folder: String) -> Option<PluginRefDto> {
    controller::plugin_host().configure(PathBuf::from(folder)).map(Into::into)
}

/// Plugins that must not be started, and all the installed ones.
#[flutter_rust_bridge::frb(sync)]
pub fn set_known_plugins(blocked: Vec<PluginRefDto>, installed: Vec<PluginRefDto>) {
    let refs = |l: Vec<PluginRefDto>| l.iter().filter_map(|p| p.to_ref()).collect();
    controller::plugin_host().set_known(refs(blocked), refs(installed));
}

// ---- the plugins of the project -----------------------------------------------

#[flutter_rust_bridge::frb(sync)]
pub fn plugin_views() -> Vec<PluginView> {
    controller::plugin_host()
        .views()
        .into_iter()
        .map(|v| {
            let (status, message) = match v.status {
                Status::Loading => (PluginStatus::Loading, String::new()),
                Status::Ready => (PluginStatus::Ready, String::new()),
                Status::Trouble(Trouble::Missing, m) => (PluginStatus::Missing, m),
                Status::Trouble(Trouble::Blocked, m) => (PluginStatus::Blocked, m),
                Status::Trouble(Trouble::Failed, m) => (PluginStatus::Failed, m),
            };
            PluginView {
                key: v.key.to_string(),
                plugin: v.plugin.into(),
                name: v.name,
                status,
                message,
                latency: v.latency,
                has_window: v.has_gui,
                window_open: v.gui_open,
            }
        })
        .collect()
}

pub fn plugin_events(sink: StreamSink<PluginEventDto>) {
    controller::plugin_host().set_sink(Box::new(move |(key, kind)| {
        let (kind, param, value) = match kind {
            EventKind::View => (PluginEventKind::View, 0, 0.0),
            EventKind::Params => (PluginEventKind::Params, 0, 0.0),
            EventKind::Values => (PluginEventKind::ManyValues, 0, 0.0),
            EventKind::Dirty => (PluginEventKind::Dirty, 0, 0.0),
            EventKind::Value(p, v) => (PluginEventKind::Value, p, v),
            EventKind::GestureBegin(p) => (PluginEventKind::GestureBegin, p, 0.0),
            EventKind::GestureEnd(p) => (PluginEventKind::GestureEnd, p, 0.0),
            EventKind::PlayPause => (PluginEventKind::PlayPause, 0, 0.0),
        };
        sink.add(PluginEventDto { key: key.to_string(), kind, param, value }).is_ok()
    }));
}

/// Tries again to start a plugin that did not.
#[flutter_rust_bridge::frb(sync)]
pub fn retry_plugin(key: String) {
    if let Some(k) = PluginKey::parse(&key) {
        controller::plugin_host().retry(k);
    }
}

/// The settings of every running plugin, for saving.
pub fn plugin_states() -> Vec<PluginStateDto> {
    controller::plugin_host().states().into_iter().map(|(k, state)| PluginStateDto { key: k.to_string(), state }).collect()
}

/// Settings for the plugin that `key` gets with the next sync.
#[flutter_rust_bridge::frb(sync)]
pub fn offer_plugin_state(key: String, plugin: PluginRefDto, state: Vec<u8>) {
    if let (Some(k), Some(p)) = (PluginKey::parse(&key), plugin.to_ref()) {
        controller::plugin_host().offer_state(k, p, state);
    }
}

/// The plugin `to` gets with the next sync starts as a copy of `from`.
#[flutter_rust_bridge::frb(sync)]
pub fn copy_plugin_state(from: String, to: String) {
    if let (Some(a), Some(b)) = (PluginKey::parse(&from), PluginKey::parse(&to)) {
        controller::plugin_host().copy_state(a, b);
    }
}

/// Another project is opened: every plugin starts anew with the next sync,
/// and settings remembered for undo are dropped. Amp modelers forget
/// their models too (effect ids repeat between projects).
#[flutter_rust_bridge::frb(sync)]
pub fn forget_plugin_states() {
    let mut c = controller::lock();
    c.renew_plugins();
    c.forget_kiln_models();
}

// ---- parameters and windows ------------------------------------------------------

pub fn plugin_params(key: String) -> anyhow::Result<Vec<PluginParam>> {
    Ok(controller::plugin_host().params(self::key(&key)?).into_iter().map(Into::into).collect())
}

/// The current values of `ids`; parameters that do not exist are left out.
pub fn plugin_values(key: String, ids: Vec<u32>) -> anyhow::Result<Vec<PluginValue>> {
    let found = controller::plugin_host().values(self::key(&key)?, ids.clone());
    Ok(ids.into_iter().zip(found).filter_map(|(id, v)| v.map(|(value, text)| PluginValue { id, value, text })).collect())
}

/// `value` of a parameter as the plugin writes it.
pub fn plugin_value_text(key: String, param: u32, value: f64) -> Option<String> {
    controller::plugin_host().text(PluginKey::parse(&key)?, param, value)
}

/// The value that `text` stands for, if the plugin understands it.
pub fn plugin_parse_text(key: String, param: u32, text: String) -> Option<f64> {
    controller::plugin_host().parse(PluginKey::parse(&key)?, param, text)
}

#[flutter_rust_bridge::frb(sync)]
pub fn set_plugin_param(key: String, param: u32, value: f64) {
    if let Some(k) = PluginKey::parse(&key).filter(|_| value.is_finite()) {
        controller::plugin_host().set_param(k, param, value);
    }
}

/// Opens the plugin's own window above the app's, or brings it forward.
pub fn open_plugin_window(key: String, title: String, dark: bool, activate: bool) -> anyhow::Result<()> {
    controller::plugin_host().open_gui(self::key(&key)?, title, app_window(), dark, activate)
}

#[flutter_rust_bridge::frb(sync)]
pub fn close_plugin_window(key: String) {
    if let Some(k) = PluginKey::parse(&key) {
        controller::plugin_host().close_gui(k);
    }
}
