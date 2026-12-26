use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
pub enum ProjectType {
    #[default]
    Binary,
    Library,
    Workspace,
}

impl ProjectType {
    #[must_use]
    pub fn as_str(&self) -> &'static str {
        match self {
            Self::Binary => "Binary",
            Self::Library => "Library",
            Self::Workspace => "Workspace",
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
pub enum RustEdition {
    E2015,
    E2018,
    E2021,
    #[default]
    E2024,
}

impl RustEdition {
    #[must_use]
    pub fn as_str(&self) -> &'static str {
        match self {
            Self::E2015 => "2015",
            Self::E2018 => "2018",
            Self::E2021 => "2021",
            Self::E2024 => "2024",
        }
    }

    #[must_use]
    pub fn from_str_loose(s: &str) -> Self {
        match s.trim() {
            "2015" => Self::E2015,
            "2018" => Self::E2018,
            "2021" => Self::E2021,
            "2024" => Self::E2024,
            _ => Self::default(),
        }
    }
}

/// A project's library metadata stored in the central `project_state.redb` database.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(from = "RawProjectMetadata")]
pub struct ProjectMetadata {
    pub name: String,
    pub language: String,
    pub project_type: ProjectType,
    pub edition: RustEdition,
    pub created_at: String,
    pub last_edited_at: String,
    /// Pin priority when pinned (`Some(order)`), `None` when unpinned.
    pub pin: Option<i32>,
    /// Timestamp when the project was archived, `None` when active.
    pub archived_at: Option<String>,
}

impl ProjectMetadata {
    /// Whether the project is pinned.
    #[must_use]
    pub const fn is_pinned(&self) -> bool {
        self.pin.is_some()
    }

    /// Whether the project is archived.
    #[must_use]
    pub const fn is_archived(&self) -> bool {
        self.archived_at.is_some()
    }
}

/// Deserialization shape accepting both the current format (`pin`,
/// `archived_at`) and legacy metadata (`is_pinned`, `pin_order`,
/// `is_archived`, `archived_at`).
#[derive(Deserialize)]
struct RawProjectMetadata {
    name: String,
    language: String,
    project_type: ProjectType,
    edition: RustEdition,
    created_at: String,
    last_edited_at: String,
    #[serde(default)]
    pin: Option<i32>,
    #[serde(default)]
    is_pinned: Option<bool>,
    #[serde(default)]
    pin_order: Option<i32>,
    #[serde(default)]
    is_archived: Option<bool>,
    #[serde(default)]
    archived_at: Option<String>,
}

impl From<RawProjectMetadata> for ProjectMetadata {
    fn from(raw: RawProjectMetadata) -> Self {
        let pin = raw.pin.or_else(|| match raw.is_pinned {
            Some(true) => Some(raw.pin_order.unwrap_or(1)),
            _ => None,
        });
        let archived_at = raw.archived_at.or_else(|| match raw.is_archived {
            Some(true) => Some(raw.last_edited_at.clone()),
            _ => None,
        });
        Self {
            name: raw.name,
            language: raw.language,
            project_type: raw.project_type,
            edition: raw.edition,
            created_at: raw.created_at,
            last_edited_at: raw.last_edited_at,
            pin,
            archived_at,
        }
    }
}

/// A project listed by the app.
///
/// It carries the metadata of the project alongside the derived fields that
/// are not stored in `project.json`.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ProjectInfo {
    pub id: String,
    pub path: String,
    pub metadata: ProjectMetadata,
    pub target_binary: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ProjectDescriptor {
    pub name: String,
    pub parent_dir: String,
    pub project_type: ProjectType,
    pub edition: RustEdition,
    pub author: Option<String>,
    pub initialize_git: bool,
    pub custom_template_id: Option<String>,
}

/// A project template offered by the Template Hub.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ProjectTemplateInfo {
    pub id: String,
    pub name: String,
    pub category: String,
    pub description: String,
    pub author: String,
    pub tags: Vec<String>,
    pub project_type: ProjectType,
    pub files: Vec<String>,
}

#[cfg(test)]
mod tests {
    use super::{ProjectMetadata, ProjectType, RustEdition};

    #[test]
    fn test_the_default_edition_is_the_latest_supported() {
        assert_eq!(RustEdition::default(), RustEdition::E2024);
    }

    #[test]
    fn test_the_edition_strings_round_trip() {
        for edition in [
            RustEdition::E2015,
            RustEdition::E2018,
            RustEdition::E2021,
            RustEdition::E2024,
        ] {
            assert_eq!(RustEdition::from_str_loose(edition.as_str()), edition);
        }
    }

    #[test]
    fn test_an_unknown_edition_falls_back_to_the_default() {
        assert_eq!(RustEdition::from_str_loose(" 2024 "), RustEdition::E2024);
        assert_eq!(RustEdition::from_str_loose(""), RustEdition::default());
        assert_eq!(
            RustEdition::from_str_loose("future"),
            RustEdition::default()
        );
    }

    #[test]
    fn test_legacy_metadata_json_migrates_pin_and_archive() {
        let json = r#"{
            "name": "legacy_crate",
            "language": "Rust",
            "project_type": "Binary",
            "edition": "E2021",
            "created_at": "2026-01-01T00:00:00Z",
            "last_edited_at": "2026-02-01T00:00:00Z",
            "is_pinned": true,
            "pin_order": 3,
            "is_archived": true,
            "archived_at": "2026-03-01T00:00:00Z"
        }"#;
        let meta: ProjectMetadata = serde_json::from_str(json).unwrap();
        assert_eq!(meta.pin, Some(3));
        assert!(meta.is_pinned());
        assert_eq!(meta.archived_at.as_deref(), Some("2026-03-01T00:00:00Z"));
        assert!(meta.is_archived());
    }

    #[test]
    fn test_legacy_unpinned_and_archived_without_timestamp_migrates() {
        let json = r#"{
            "name": "legacy_crate",
            "language": "Rust",
            "project_type": "Library",
            "edition": "E2024",
            "created_at": "2026-01-01T00:00:00Z",
            "last_edited_at": "2026-02-01T00:00:00Z",
            "is_pinned": false,
            "pin_order": 7,
            "is_archived": true,
            "archived_at": null
        }"#;
        let meta: ProjectMetadata = serde_json::from_str(json).unwrap();
        assert_eq!(meta.pin, None);
        assert!(!meta.is_pinned());
        assert_eq!(meta.archived_at.as_deref(), Some("2026-02-01T00:00:00Z"));
        assert!(meta.is_archived());
    }

    #[test]
    fn test_new_metadata_json_round_trips() {
        let meta = ProjectMetadata {
            name: "modern".to_string(),
            language: "Rust".to_string(),
            project_type: ProjectType::Binary,
            edition: RustEdition::E2024,
            created_at: "2026-12-01T00:00:00Z".to_string(),
            last_edited_at: "2026-12-02T00:00:00Z".to_string(),
            pin: Some(2),
            archived_at: None,
        };
        let json = serde_json::to_string(&meta).unwrap();
        assert!(!json.contains("is_pinned"));
        assert!(!json.contains("pin_order"));
        assert!(!json.contains("is_archived"));
        let reloaded: ProjectMetadata = serde_json::from_str(&json).unwrap();
        assert_eq!(reloaded, meta);
    }
}
