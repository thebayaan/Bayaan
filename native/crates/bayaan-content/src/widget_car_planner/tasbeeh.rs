//! Pending widget tasbeeh taps: parsing, planning, display counts and reconciliation
//! into the user database.

use super::*;

// ── Pending Widget Tasbeeh Reconciliation (`drain_pending_widget_tasbeeh`) ──

/// One queued Tasbeeh tap/reset entry (`modules/bayaan-widgets/src/tasbeeh.ts` &
/// `targets/widgets/Support/WidgetModels.swift`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PendingTasbeehEntry {
    pub dhikr_id: String,
    pub count: u32,
    /// Local calendar day (`"YYYY-MM-DD"`), or `None` for legacy keyless FFI map/array payloads.
    pub day: Option<String>,
    #[serde(default)]
    pub reset: bool,
    /// Optional explicit target count override (legacy FFI payloads).
    #[serde(default)]
    pub target_count: Option<u32>,
}

/// Folded per-dhikr operation to apply to `UserDb` (`tasbeeh.ts:TasbeehOp`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PlannedTasbeehOp {
    pub reset: bool,
    pub increments: u32,
    pub target_count: Option<u32>,
}

/// Result returned by [`reconcile_pending_widget_tasbeeh_into_db`].
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct TasbeehReconciliationReport {
    pub local_ymd: String,
    pub applied_increments: u32,
    pub resets_applied: u32,
    pub stale_entries_dropped: u32,
    pub per_dhikr_ops: BTreeMap<String, PlannedTasbeehOp>,
}

/// Parses pending widget Tasbeeh JSON from ALL supported wire shapes:
/// 1. Standard iOS/Android `PendingTasbeeh[]` (`[{"dhikrId":"91","count":3,"day":"2026-12-11","reset":false}]`)
/// 2. Legacy FFI array (`[{"dhikr_key":"91","delta":3,"target_count":100}]`)
/// 3. Legacy FFI object map (`{"91": 3}` or `{"91": {"delta": 3, "targetCount": 100}}`)
pub fn parse_pending_tasbeeh(pending_json: &str) -> BayaanResult<Vec<PendingTasbeehEntry>> {
    let trimmed = pending_json.trim();
    if trimmed.is_empty() || trimmed == "[]" || trimmed == "{}" || trimmed == "null" {
        return Ok(Vec::new());
    }
    let val: Value =
        serde_json::from_str(trimmed).map_err(|e| BayaanError::SerializationError {
            message: format!("invalid pending widget tasbeeh JSON: {e}"),
        })?;

    match val {
        Value::Array(items) => {
            let mut out = Vec::new();
            for item in items {
                let Some(obj) = item.as_object() else {
                    continue;
                };
                let Some(dhikr_id) = obj
                    .get("dhikrId")
                    .or_else(|| obj.get("dhikr_key"))
                    .or_else(|| obj.get("dhikr_id"))
                    .or_else(|| obj.get("dhikrKey"))
                    .and_then(Value::as_str)
                    .map(str::trim)
                    .filter(|s| !s.is_empty())
                else {
                    continue;
                };
                let reset = obj.get("reset").and_then(Value::as_bool).unwrap_or(false);
                let count = obj
                    .get("count")
                    .or_else(|| obj.get("delta"))
                    .or_else(|| obj.get("increments"))
                    .and_then(Value::as_u64)
                    .and_then(|n| u32::try_from(n).ok())
                    .unwrap_or(if reset { 0 } else { 1 });
                let day = obj
                    .get("day")
                    .and_then(Value::as_str)
                    .map(str::trim)
                    .filter(|s| !s.is_empty())
                    .map(str::to_owned);
                let target_count = obj
                    .get("targetCount")
                    .or_else(|| obj.get("target_count"))
                    .and_then(Value::as_u64)
                    .and_then(|n| u32::try_from(n).ok())
                    .filter(|&n| n > 0);
                if reset || count > 0 {
                    out.push(PendingTasbeehEntry {
                        dhikr_id: dhikr_id.to_owned(),
                        count,
                        day,
                        reset,
                        target_count,
                    });
                }
            }
            Ok(out)
        }
        Value::Object(map) => {
            let mut out = Vec::new();
            for (k, v) in map {
                let key = k.trim();
                if key.is_empty() {
                    continue;
                }
                if let Some(delta) = v.as_u64().and_then(|n| u32::try_from(n).ok()) {
                    if delta > 0 {
                        out.push(PendingTasbeehEntry {
                            dhikr_id: key.to_owned(),
                            count: delta,
                            day: None,
                            reset: false,
                            target_count: None,
                        });
                    }
                } else if let Some(obj) = v.as_object() {
                    let reset = obj.get("reset").and_then(Value::as_bool).unwrap_or(false);
                    let delta = obj
                        .get("delta")
                        .or_else(|| obj.get("count"))
                        .or_else(|| obj.get("increments"))
                        .and_then(Value::as_u64)
                        .and_then(|n| u32::try_from(n).ok())
                        .unwrap_or(0);
                    let target_count = obj
                        .get("target_count")
                        .or_else(|| obj.get("targetCount"))
                        .and_then(Value::as_u64)
                        .and_then(|n| u32::try_from(n).ok())
                        .filter(|&n| n > 0);
                    let day = obj
                        .get("day")
                        .and_then(Value::as_str)
                        .map(str::trim)
                        .filter(|s| !s.is_empty())
                        .map(str::to_owned);
                    if reset || delta > 0 {
                        out.push(PendingTasbeehEntry {
                            dhikr_id: key.to_owned(),
                            count: delta,
                            day,
                            reset,
                            target_count,
                        });
                    }
                }
            }
            Ok(out)
        }
        _ => Err(BayaanError::SerializationError {
            message: "pending widget tasbeeh JSON must be an array or object".to_owned(),
        }),
    }
}

/// Folds pending widget Tasbeeh entries for `today_ymd` into per-dhikr reset + increment ops
/// (`modules/bayaan-widgets/src/tasbeeh.ts:planTasbeehOps`), returning `(ops, stale_dropped)`.
pub fn plan_tasbeeh_ops(
    entries: &[PendingTasbeehEntry],
    today_ymd: &str,
) -> (BTreeMap<String, PlannedTasbeehOp>, u32) {
    let mut ops: BTreeMap<String, PlannedTasbeehOp> = BTreeMap::new();
    let mut stale_dropped = 0u32;

    for entry in entries {
        if let Some(ref day) = entry.day
            && day != today_ymd
        {
            stale_dropped = stale_dropped.saturating_add(1);
            continue;
        }
        if entry.reset {
            ops.insert(
                entry.dhikr_id.clone(),
                PlannedTasbeehOp {
                    reset: true,
                    increments: 0,
                    target_count: entry.target_count,
                },
            );
            continue;
        }
        if entry.count == 0 {
            continue;
        }
        let op = ops
            .entry(entry.dhikr_id.clone())
            .or_insert(PlannedTasbeehOp {
                reset: false,
                increments: 0,
                target_count: entry.target_count,
            });
        op.increments = op.increments.saturating_add(entry.count);
        if entry.target_count.is_some() {
            op.target_count = entry.target_count;
        }
    }

    (ops, stale_dropped)
}

/// Appends one widget Tasbeeh tap or reset to `existing`, merging consecutive taps on the same
/// dhikr/day and dropping prior days (`WidgetLogic.appendPending` & `TasbeehLogic.append`).
pub fn append_pending_tasbeeh(
    existing: &[PendingTasbeehEntry],
    dhikr_id: &str,
    today_ymd: &str,
    reset: bool,
) -> Vec<PendingTasbeehEntry> {
    let mut out: Vec<PendingTasbeehEntry> = existing
        .iter()
        .filter(|e| e.day.as_deref() == Some(today_ymd))
        .cloned()
        .collect();
    if !reset
        && let Some(last) = out.last_mut()
        && last.dhikr_id == dhikr_id
        && !last.reset
    {
        last.count = last.count.saturating_add(1);
        return out;
    }
    out.push(PendingTasbeehEntry {
        dhikr_id: dhikr_id.to_owned(),
        count: if reset { 0 } else { 1 },
        day: Some(today_ymd.to_owned()),
        reset,
        target_count: None,
    });
    out
}

/// Optimistic display count rendered by `TasbeehWidget` before app drain
/// (`WidgetLogic.tasbeehDisplayCount` & `TasbeehLogic.displayCount`).
pub fn tasbeeh_display_count(
    entry: Option<&WidgetTasbeehEntry>,
    pending: &[PendingTasbeehEntry],
    dhikr_id: &str,
    today_ymd: &str,
) -> u32 {
    let mut count = match entry {
        Some(e) if e.day == today_ymd => e.count,
        _ => 0,
    };
    for p in pending {
        if p.dhikr_id != dhikr_id {
            continue;
        }
        if let Some(ref day) = p.day
            && day != today_ymd
        {
            continue;
        }
        if p.reset {
            count = 0;
        } else {
            count = count.saturating_add(p.count);
        }
    }
    count
}

/// Reconciles queued App Group / SharedPreferences Tasbeeh deltas into [`UserDb`] deterministically
/// for `time`, honoring `day` filtering, `reset: true`, and batched increments.
pub fn reconcile_pending_widget_tasbeeh_into_db(
    user_db: &UserDb,
    pending_json: &str,
    time: &LocalTimeContext,
    now_ms: i64,
    default_targets: &BTreeMap<String, u32>,
) -> BayaanResult<TasbeehReconciliationReport> {
    time.validate()?;
    let today = time.date_ymd();
    let entries = parse_pending_tasbeeh(pending_json)?;
    let (ops, stale_entries_dropped) = plan_tasbeeh_ops(&entries, &today);

    let mut applied_increments = 0u32;
    let mut resets_applied = 0u32;
    let mut db_ops = Vec::with_capacity(ops.len());

    for (dhikr_key, op) in &ops {
        let target = op
            .target_count
            .or_else(|| default_targets.get(dhikr_key).copied())
            .unwrap_or(TASBEEH_BEADS_IN_RING)
            .max(1);
        applied_increments = applied_increments.saturating_add(op.increments);
        resets_applied = resets_applied.saturating_add(u32::from(op.reset));
        db_ops.push(TasbihOp {
            dhikr_key: dhikr_key.clone(),
            reset: op.reset,
            increments: op.increments,
            target_count: target,
        });
    }
    // One transaction: on an error the caller queues the whole payload again.
    user_db.apply_tasbih_ops(&today, &db_ops, now_ms)?;

    Ok(TasbeehReconciliationReport {
        local_ymd: today,
        applied_increments,
        resets_applied,
        stale_entries_dropped,
        per_dhikr_ops: ops,
    })
}
