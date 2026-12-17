//! A plugin as a channel's instrument.

use crate::plugins::{PluginRef, PluginRuntime};

/// Plugin channel description. Cloning yields one without a runtime: the
/// engine owns the only one there is.
pub struct PluginInstrument {
    pub plugin: PluginRef,
    /// The instance the controller asked for (0 = none yet).
    pub serial: u64,
    pub runtime: Option<Box<PluginRuntime>>,
}

impl PluginInstrument {
    pub fn new(plugin: PluginRef) -> Self {
        Self { plugin, serial: 0, runtime: None }
    }
}

impl Clone for PluginInstrument {
    fn clone(&self) -> Self {
        Self { plugin: self.plugin.clone(), serial: self.serial, runtime: None }
    }
}

impl std::fmt::Debug for PluginInstrument {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("PluginInstrument")
            .field("plugin", &self.plugin)
            .field("serial", &self.serial)
            .field("runtime", &self.runtime.is_some())
            .finish()
    }
}
