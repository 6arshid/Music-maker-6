//! What Android needs before audio and MIDI work: cpal and midir ask the
//! system through Java, with the app's context. A library that Dart opens is
//! not told about either, so `MainActivity` hands them over at the start.

use std::sync::Once;

use jni::errors::LogErrorAndDefault;
use jni::objects::JObject;
use jni::EnvUnowned;

static ONCE: Once = Once::new();

/// `MainActivity.initEngine(context)`. Only the first call counts: the
/// activity can be made anew while the process lives on.
#[no_mangle]
pub extern "system" fn Java_com_sixarshid_musicmaker6_MainActivity_initEngine<'a>(
    mut env: EnvUnowned<'a>,
    _activity: JObject<'a>,
    context: JObject<'a>,
) {
    env.with_env(|env| -> jni::errors::Result<()> {
        let vm = env.get_java_vm()?;
        let context = env.new_global_ref(context)?;
        ONCE.call_once(|| {
            // SAFETY: the VM lives as long as the process, and the global
            // reference is never given back.
            unsafe { ndk_context::initialize_android_context(vm.get_raw().cast(), context.into_raw().cast()) };
        });
        Ok(())
    })
    .resolve::<LogErrorAndDefault>()
}
