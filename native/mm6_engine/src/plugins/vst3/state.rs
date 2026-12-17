//! The settings of a VST3 plugin as we keep them: a standard `.vstpreset`
//! file, which other programs read and write, too.

/// The contents of a `.vstpreset` file: whose it is, the component's state
/// and the controller's.
#[derive(Debug, Default, PartialEq)]
pub struct Preset {
    pub class: String,
    pub component: Vec<u8>,
    pub controller: Vec<u8>,
}

impl Preset {
    const HEADER: usize = 48;

    pub fn write(&self) -> Vec<u8> {
        let list = Self::HEADER + self.component.len() + self.controller.len();
        let mut out = Vec::with_capacity(list + 64);
        out.extend_from_slice(b"VST3");
        out.extend_from_slice(&1i32.to_le_bytes());
        let mut class = self.class.clone().into_bytes();
        class.resize(32, b'0');
        out.extend_from_slice(&class);
        out.extend_from_slice(&(list as i64).to_le_bytes());
        out.extend_from_slice(&self.component);
        out.extend_from_slice(&self.controller);
        out.extend_from_slice(b"List");
        let parts = [(b"Comp", Self::HEADER, self.component.len()), (b"Cont", Self::HEADER + self.component.len(), self.controller.len())];
        out.extend_from_slice(&(parts.len() as i32).to_le_bytes());
        for (name, at, size) in parts {
            out.extend_from_slice(name);
            out.extend_from_slice(&(at as i64).to_le_bytes());
            out.extend_from_slice(&(size as i64).to_le_bytes());
        }
        out
    }

    pub fn read(data: &[u8]) -> Option<Self> {
        let i64_at = |at: usize| Some(i64::from_le_bytes(data.get(at..at.checked_add(8)?)?.try_into().ok()?));
        if data.get(..4)? != b"VST3" {
            return None;
        }
        let list = usize::try_from(i64_at(40)?).ok()?;
        if data.get(list..list.checked_add(4)?)? != b"List" {
            return None;
        }
        let count = i32::from_le_bytes(data.get(list + 4..list + 8)?.try_into().ok()?);
        let mut p = Self { class: String::from_utf8_lossy(&data[8..40]).into_owned(), ..Self::default() };
        for i in 0..count.clamp(0, 64) as usize {
            let at = list + 8 + i * 20;
            let (from, size) = (usize::try_from(i64_at(at + 4)?).ok()?, usize::try_from(i64_at(at + 12)?).ok()?);
            let part = data.get(from..from.checked_add(size)?)?.to_vec();
            match &data[at..at + 4] {
                b"Comp" => p.component = part,
                b"Cont" => p.controller = part,
                _ => {}
            }
        }
        Some(p)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn presets_survive_the_file() {
        let p = Preset { class: "6E33225254224A00AA69301AF318797D".into(), component: vec![1, 2, 3], controller: vec![9; 70] };
        assert_eq!(Preset::read(&p.write()), Some(p));
        assert_eq!(Preset::read(b"VST3"), None);
        assert_eq!(Preset::read(b"something else entirely, and long enough to look"), None);
        let mut broken = Preset { class: "0".repeat(32), component: vec![1; 8], controller: vec![] }.write();
        let n = broken.len();
        // The size of the first part.
        broken[n - 28] = 0xFF;
        assert_eq!(Preset::read(&broken), None, "a part that lies outside");
    }
}
