//! A plugin in an effect slot.

use super::{Effect, FxContext, FxTap};
use crate::plugins::PluginRuntime;

pub struct Plugin(pub Box<PluginRuntime>);

impl Effect for Plugin {
    fn set_param(&mut self, _index: usize, _value: f32) {}

    fn reset(&mut self) {
        self.0.reset();
    }

    fn process(&mut self, l: &mut [f32], r: &mut [f32], ctx: &FxContext, _tap: &FxTap) {
        self.0.process(l, r, ctx);
    }

    fn awake(&self) -> bool {
        self.0.awake()
    }

    fn set_plugin_param(&mut self, id: u32, value: f64) {
        self.0.set_param(id, value);
    }
}
