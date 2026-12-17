//! Our test plugins as a real file (see `src/plugins/test_plugin.rs`), for
//! tests that load one the way a plugin of somebody else is loaded. Built
//! by `cargo test`; copy the library as `something.clap` to try it in the
//! app.

#[allow(dead_code)]
#[path = "../src/plugins/test_plugin.rs"]
mod test_plugin;

#[allow(non_upper_case_globals)]
#[no_mangle]
pub static clap_entry: clap_sys::entry::clap_plugin_entry = test_plugin::ENTRY_VALUE;
