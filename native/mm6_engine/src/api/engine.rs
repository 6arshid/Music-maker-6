use crate::PPQ;

/// Static facts about the native engine, shown in About and used by the UI
/// to verify that the bridge is alive.
#[derive(Debug, Clone, PartialEq)]
pub struct EngineInfo {
    pub name: String,
    pub version: String,
    /// Ticks per quarter note used for every timeline position.
    pub ppq: u32,
}

#[flutter_rust_bridge::frb(sync)]
pub fn engine_info() -> EngineInfo {
    EngineInfo {
        name: "mm6_engine".to_owned(),
        version: env!("CARGO_PKG_VERSION").to_owned(),
        ppq: PPQ,
    }
}

#[flutter_rust_bridge::frb(init)]
pub fn init_app() {
    flutter_rust_bridge::setup_default_user_utils();
    // In a browser: find the script for the engine's own workers while it is
    // known, and make the controller now, so that the page's thread never
    // waits for another one making it.
    #[cfg(target_family = "wasm")]
    {
        crate::web::remember_script();
        drop(crate::controller::lock());
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn info_reports_ppq_960() {
        let info = engine_info();
        assert_eq!(info.ppq, 960);
        assert_eq!(info.name, "mm6_engine");
        assert!(!info.version.is_empty());
    }
}
