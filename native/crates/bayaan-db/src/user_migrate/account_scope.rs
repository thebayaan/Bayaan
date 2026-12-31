//! Which data the RN app showed, now that it has accounts: the signed-in account's or the guest's.
//!
//! The annotation rows carry an `owner_scope` (`guest` or `qf:<accountId>`), and the last-read page
//! of a signed-in reader is saved under keys that name the account. The native apps have no
//! accounts, so the import has to pick what the person saw last. The session itself is in the
//! phone's secure store, which the import does not read.

use super::*;

/// The owner scope (`qf:<accountId>`) of the account that last signed in to the RN app and did not
/// sign out, going by its `verse-annotations.db`.
///
/// Signing out deletes the account's sync state, outbox, bookmarks and notes (highlights that were
/// never synced stay), so a scope that still has any of those was not signed out.
fn signed_in_scope(conn: &Connection) -> BayaanResult<Option<String>> {
    for (table, newest) in [
        ("qf_sync_state", "updated_at"),
        // Signed in, not synced yet.
        ("qf_sync_outbox", "created_at"),
        ("notes", "updated_at"),
        ("bookmarks", "created_at"),
    ] {
        if !table_exists(conn, table)? || !column_exists(conn, table, "owner_scope")? {
            continue;
        }
        let sql = format!(
            "SELECT owner_scope FROM {table}
              WHERE owner_scope LIKE 'qf:%' ORDER BY {newest} DESC LIMIT 1"
        );
        let scope = conn
            .query_row(&sql, [], |row| row.get::<_, String>(0))
            .optional()
            .map_err(map_sqlite_err)?;
        if scope.is_some() {
            return Ok(scope);
        }
    }
    Ok(None)
}

/// The account whose data the RN app was showing, if any: the one that did not sign out, unless the
/// person has since read on as a guest. The RN app drops a session that has expired or was revoked,
/// keeps the account's rows, and from then on shows the guest's.
pub(super) fn shown_account_scope(
    bundle: &RnV2MigrationBundle,
    kv: &BTreeMap<String, String>,
) -> BayaanResult<Option<String>> {
    let Some(path) = bundle.verse_annotations_db.as_deref() else {
        return Ok(None);
    };
    if !path.is_file() {
        return Ok(None);
    }
    let legacy = open_legacy_read_only(path)?;
    let Some(scope) = signed_in_scope(&legacy)? else {
        return Ok(None);
    };
    let synced_at = last_synced_at(&legacy, &scope)?;
    let lapsed = bundle
        .mmkv_values
        .get("mushaf-session")
        .is_some_and(|session| has_read_on_as_guest(session, &scope, synced_at, kv));
    Ok((!lapsed).then_some(scope))
}

/// When the account of `scope` last synced, in Unix ms; 0 if it never did.
fn last_synced_at(conn: &Connection, scope: &str) -> BayaanResult<i64> {
    if !table_exists(conn, "qf_sync_state")? {
        return Ok(0);
    }
    let at = conn
        .query_row(
            "SELECT updated_at FROM qf_sync_state WHERE owner_scope = ?1",
            [scope],
            |row| row.get::<_, i64>(0),
        )
        .optional()
        .map_err(map_sqlite_err)?;
    Ok(at.unwrap_or(0))
}

/// Whether the reader has been on the guest's page since the account of `scope` was last active.
///
/// Signed in, the RN app moves the active recent read (`recentPages[0]` of `mushaf-settings`) and
/// then saves the page under the account's key. Signed out, it saves it under `lastReadPage`. A
/// reader that reports the page it already shows moves the recent read alone, so a newer time is
/// not enough: the read also has to stand on the guest's page and not on the account's. It has to
/// be newer than the last sync too, which may have brought in an older page from another device.
fn has_read_on_as_guest(
    session: &BTreeMap<String, Value>,
    scope: &str,
    synced_at: i64,
    kv: &BTreeMap<String, String>,
) -> bool {
    let number = |key: &str| session.get(key).and_then(whole_number);
    let page_key = format!("lastReadPage:{scope}");
    let (Some(account_page), Some(saved_at), Some(guest_page)) = (
        number(&page_key),
        number(&format!("{page_key}:updatedAt")),
        number("lastReadPage"),
    ) else {
        return false;
    };
    let latest = kv
        .get("mushaf-settings")
        .and_then(|raw| unwrap_zustand_state_with_version(raw).ok())
        .and_then(|(state, _)| state.get("recentPages")?.get(0).cloned());
    let Some(latest) = latest else {
        return false;
    };
    let number = |field: &str| latest.get(field).and_then(whole_number);
    let (Some(page), Some(read_at)) = (number("page"), number("timestamp")) else {
        return false;
    };
    read_at > saved_at.max(synced_at) && page == guest_page && page != account_page
}

/// A page or a time: MMKV holds numbers as doubles.
fn whole_number(value: &Value) -> Option<i64> {
    value
        .as_i64()
        .or_else(|| value.as_f64().map(|n| n.round() as i64))
}

/// The `ORDER BY` clause, with its parameter, under which the rows of an annotation table are
/// imported. Only the first bookmark or highlight of a verse is kept, so what the person saw comes
/// first: the account shown, then the guest, then the other accounts. None of the rows is left out:
/// what such an account never synced exists nowhere else.
///
/// Empty for a database from before accounts.
pub(super) fn visible_rows_first(
    conn: &Connection,
    table: &str,
    account: Option<&str>,
) -> BayaanResult<(&'static str, Option<String>)> {
    if !column_exists(conn, table, "owner_scope")? {
        return Ok(("", None));
    }
    Ok((
        " ORDER BY CASE owner_scope WHEN ?1 THEN 0 WHEN 'guest' THEN 1 ELSE 2 END, rowid",
        Some(account.unwrap_or_default().to_owned()),
    ))
}

/// `bundle` with the last-read page of the account shown in the place of the guest's.
///
/// Signed in, the RN app saves the page under `lastReadPage:qf:<accountId>` (and the surah shown on
/// it under `…:surahId` and `…:surahPage`) and leaves `lastReadPage` where the reader was before
/// signing in.
pub(super) fn with_account_reading_place(
    bundle: &RnV2MigrationBundle,
    account: Option<&str>,
) -> RnV2MigrationBundle {
    let mut out = bundle.clone();
    let (Some(scope), Some(session)) = (account, out.mmkv_values.get_mut("mushaf-session")) else {
        return out;
    };
    let page_key = format!("lastReadPage:{scope}");
    let Some(page) = session.get(&page_key).cloned() else {
        return out;
    };
    session.insert("lastReadPage".to_owned(), page);
    for (name, suffix) in [
        ("lastReadSurahId", "surahId"),
        ("lastReadSurahPage", "surahPage"),
    ] {
        match session.get(&format!("{page_key}:{suffix}")).cloned() {
            Some(value) => session.insert(name.to_owned(), value),
            // The guest's surah does not belong to the account's page.
            None => session.remove(name),
        };
    }
    out
}
