use serde::{Deserialize, Serialize};

#[derive(Serialize, Deserialize, Debug, PartialEq, Clone, Default)]
#[serde(default)]
pub struct Privacy {
    pub crashes: bool,
    pub usage: bool,
    pub asked: bool,
    /// Random, made on first launch; names nobody.
    pub install: String,
}

#[cfg(test)]
mod tests {
    use crate::Store;

    #[test]
    fn a_desktop_json_from_before_privacy_sends_nothing_and_asks() {
        let s: Store = serde_json::from_str(r#"{"projects": []}"#).expect("old store");
        assert!(!s.privacy.crashes && !s.privacy.usage && !s.privacy.asked);
    }
}
