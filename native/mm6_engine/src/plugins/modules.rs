//! Plugin files of every format, behind one door.

use std::collections::HashMap;
use std::rc::Rc;
use std::sync::Arc;

use super::clap::{ClapInstance, ClapModule};
use super::pe::Pe;
use super::vst2::{Vst2Instance, Vst2Module};
use super::vst3::{Vst3Instance, Vst3Module};
use super::{Format, Instance, PluginInfo, PluginRef};

/// What kind of plugin file `path` is; None when it is none. Does not run
/// anything in it. Files called `.dll` may be anything: what they export
/// tells.
pub fn format_of(path: &str) -> Option<Format> {
    #[cfg(test)]
    if let Some(name) = path.strip_prefix("test:") {
        return Some(if name.starts_with("vst3") {
            Format::Vst3
        } else if name.starts_with("vst2") {
            Format::Vst2
        } else {
            Format::Clap
        });
    }
    let name = path.to_ascii_lowercase();
    if name.ends_with(".clap") {
        Some(Format::Clap)
    } else if name.ends_with(".vst3") {
        Some(Format::Vst3)
    } else if name.ends_with(".dll") {
        let mut pe = Pe::open(path)?;
        if pe.exports("VSTPluginMain") || (pe.exports("main") && !pe.exports("GetPluginFactory")) {
            Some(Format::Vst2)
        } else if pe.exports("GetPluginFactory") {
            Some(Format::Vst3)
        } else if pe.exports("clap_entry") {
            Some(Format::Clap)
        } else {
            None
        }
    } else {
        None
    }
}

/// Reads a plugin file in this process. Only the scan child and tests do.
pub fn read(path: &str) -> anyhow::Result<Vec<PluginInfo>> {
    // Never unloaded: see `library.rs`.
    match format_of(path).ok_or_else(|| anyhow::anyhow!("this is not a plugin"))? {
        Format::Clap => Ok(ClapModule::open(path)?.plugins()),
        Format::Vst3 => Ok(Vst3Module::open(path)?.plugins()),
        Format::Vst2 => Vst2Module::open(path)?.plugins(),
    }
}

/// Every file opened so far, kept for good (see `library.rs`).
#[derive(Default)]
pub struct Modules {
    clap: HashMap<String, Arc<ClapModule>>,
    vst3: HashMap<String, Arc<Vst3Module>>,
    vst2: HashMap<String, Arc<Vst2Module>>,
}

fn kept<M>(all: &mut HashMap<String, Arc<M>>, path: &str, open: impl FnOnce(&str) -> anyhow::Result<M>) -> anyhow::Result<Arc<M>> {
    if let Some(m) = all.get(path) {
        return Ok(m.clone());
    }
    #[allow(clippy::arc_with_non_send_sync)] // shared by instances of one thread
    let m = Arc::new(open(path)?);
    all.insert(path.to_owned(), m.clone());
    Ok(m)
}

impl Modules {
    /// A new instance of `p`, which must be installed where it says.
    pub fn create(&mut self, p: &PluginRef) -> anyhow::Result<Rc<dyn Instance>> {
        Ok(match p.format {
            Format::Clap => Rc::new(ClapInstance::create(&kept(&mut self.clap, &p.path, ClapModule::open)?, &p.id)?),
            Format::Vst3 => Rc::new(Vst3Instance::create(&kept(&mut self.vst3, &p.path, Vst3Module::open)?, &p.id)?),
            Format::Vst2 => Rc::new(Vst2Instance::create(&kept(&mut self.vst2, &p.path, Vst2Module::open)?, &p.id)?),
        })
    }
}
