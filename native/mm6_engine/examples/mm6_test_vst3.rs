//! Our VST3 test plugins as a real file (see `src/plugins/test_vst3.rs`).
//! Built by `cargo test`; copy the library as `something.vst3` to try it in
//! the app.

#[allow(dead_code)]
#[path = "../src/plugins/test_vst3.rs"]
mod test_vst3;

#[no_mangle]
extern "system" fn GetPluginFactory() -> *mut vst3::Steinberg::IPluginFactory {
    test_vst3::factory()
}
