//! Capability resolver for the Home card options sheet.

use serde::{Deserialize, Serialize};

// ── Home Card Options Sheet Capability Resolver ─────────────────────────────

/// Variant of `HomeCardOptionsSheet` (`components/sheets/options/homeCardOptions.tsx`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum HomeCardVariant {
    Recent,
    Reciter,
}

/// Action identifier inside `HomeCardOptionsSheet` in canonical display order.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum HomeCardActionId {
    Continue,
    Queue,
    Reciter,
    Favorite,
    Love,
    Collection,
    Share,
    Remove,
}

/// Input payload for [`resolve_home_card_options`].
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct HomeCardOptionsInput {
    pub reciter_id: String,
    pub reciter_name: String,
    pub surah_id: Option<u16>,
    pub surah_name: Option<String>,
    pub rewayat_id: Option<String>,
    pub user_recitation_id: Option<String>,
    pub upload_resolved: bool,
    pub upload_reciter_id: Option<String>,
    pub upload_surah_id: Option<u16>,
    pub is_favorite_reciter: bool,
    pub is_loved: bool,
    pub variant: HomeCardVariant,
}

/// One resolved action row in `HomeCardOptionsSheet`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct HomeCardAction {
    pub id: HomeCardActionId,
    pub label_en: String,
    pub sf_symbol: String,
    pub destructive: bool,
}

/// Resolved sheet header, capability flags, and ordered actions (`homeCardOptions.tsx`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct HomeCardOptionsPlan {
    pub title: String,
    pub subtitle: Option<String>,
    pub is_upload: bool,
    pub can_add_to_queue: bool,
    pub can_use_reciter: bool,
    pub can_use_recitation: bool,
    pub can_share: bool,
    pub actions: Vec<HomeCardAction>,
}

/// Resolves exact `HomeCardOptionsSheet` capability flags and ordered actions
/// (`home_adhkar_contract_reference.json:646-729`).
pub fn resolve_home_card_options(input: &HomeCardOptionsInput) -> HomeCardOptionsPlan {
    let is_upload = input.user_recitation_id.is_some();
    let action_reciter_id = if is_upload {
        input.upload_reciter_id.as_deref()
    } else if input.reciter_id.is_empty() {
        None
    } else {
        Some(input.reciter_id.as_str())
    };
    let action_surah_id = if is_upload {
        input.upload_surah_id
    } else {
        input.surah_id
    };

    let can_add_to_queue = !is_upload || input.upload_resolved;
    let can_use_reciter = action_reciter_id.is_some();
    let can_use_recitation =
        !is_upload || (action_reciter_id.is_some() && action_surah_id.is_some());
    let can_share = !is_upload;

    let (title, subtitle) = match input.variant {
        HomeCardVariant::Recent => (
            input
                .surah_name
                .clone()
                .unwrap_or_else(|| input.reciter_name.clone()),
            Some(input.reciter_name.clone()),
        ),
        HomeCardVariant::Reciter => (input.reciter_name.clone(), None),
    };

    let is_recent = input.variant == HomeCardVariant::Recent;
    let mut actions = Vec::with_capacity(8);

    if is_recent {
        actions.push(HomeCardAction {
            id: HomeCardActionId::Continue,
            label_en: "Continue playing".to_owned(),
            sf_symbol: "play".to_owned(),
            destructive: false,
        });
    }
    if is_recent && can_add_to_queue {
        actions.push(HomeCardAction {
            id: HomeCardActionId::Queue,
            label_en: "Add to queue".to_owned(),
            sf_symbol: "text.badge.plus".to_owned(),
            destructive: false,
        });
    }
    if can_use_reciter {
        actions.push(HomeCardAction {
            id: HomeCardActionId::Reciter,
            label_en: "Go to reciter".to_owned(),
            sf_symbol: "person".to_owned(),
            destructive: false,
        });
        actions.push(HomeCardAction {
            id: HomeCardActionId::Favorite,
            label_en: if input.is_favorite_reciter {
                "Remove reciter from favorites".to_owned()
            } else {
                "Add reciter to favorites".to_owned()
            },
            sf_symbol: if input.is_favorite_reciter {
                "star.fill".to_owned()
            } else {
                "star".to_owned()
            },
            destructive: false,
        });
    }
    if is_recent && can_use_recitation {
        actions.push(HomeCardAction {
            id: HomeCardActionId::Love,
            label_en: if input.is_loved {
                "Remove from loved".to_owned()
            } else {
                "Add to loved".to_owned()
            },
            sf_symbol: if input.is_loved {
                "heart.fill".to_owned()
            } else {
                "heart".to_owned()
            },
            destructive: false,
        });
        actions.push(HomeCardAction {
            id: HomeCardActionId::Collection,
            label_en: "Add to collection".to_owned(),
            sf_symbol: "plus.circle".to_owned(),
            destructive: false,
        });
    }
    if can_share {
        actions.push(HomeCardAction {
            id: HomeCardActionId::Share,
            label_en: "Share".to_owned(),
            sf_symbol: "square.and.arrow.up".to_owned(),
            destructive: false,
        });
    }
    if is_recent {
        actions.push(HomeCardAction {
            id: HomeCardActionId::Remove,
            label_en: "Remove from recents".to_owned(),
            sf_symbol: "minus.circle".to_owned(),
            destructive: true,
        });
    }

    HomeCardOptionsPlan {
        title,
        subtitle,
        is_upload,
        can_add_to_queue,
        can_use_reciter,
        can_use_recitation,
        can_share,
        actions,
    }
}
