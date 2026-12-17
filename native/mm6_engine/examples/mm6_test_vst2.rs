//! Our VST2 test plugins as a real file (see `src/plugins/test_vst2.rs`).
//! Built by `cargo test`; a `.dll` like this one is what the app looks for.

#[allow(dead_code, unused_imports)]
mod plugins {
    /// The few definitions of the host that the plugin shares.
    #[path = "../../src/plugins/vst2_abi.rs"]
    pub mod vst2_abi;
    #[path = "../../src/plugins/test_vst2.rs"]
    pub mod test_vst2;
}

/// # Safety
/// Called by a VST2 host with its callback.
#[no_mangle]
pub unsafe extern "C" fn VSTPluginMain(host: plugins::vst2_abi::Master) -> *mut plugins::vst2_abi::Effect {
    plugins::test_vst2::main(host)
}
