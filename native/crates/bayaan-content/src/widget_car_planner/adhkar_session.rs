//! Adhkar widget session: its initial state, reducer and deep link.

use super::*;

/// Initializes a fresh `AdhkarWidget` session for `(period, day, repeat_counts)`.
pub fn fresh_widget_adhkar_session(
    period: WidgetAdhkarPeriodKind,
    day: &str,
    repeat_counts: &[u32],
) -> WidgetAdhkarSessionState {
    WidgetAdhkarSessionState {
        period,
        day: day.to_owned(),
        index: 0,
        remaining: repeat_counts.first().copied().unwrap_or(1).max(1),
        completed: false,
        started_at_ms: None,
    }
}

/// Resolves a stored `AdhkarWidget` session against current period/day, resetting if stale.
pub fn resolve_widget_adhkar_session(
    stored: Option<&WidgetAdhkarSessionState>,
    period: WidgetAdhkarPeriodKind,
    day: &str,
    repeat_counts: &[u32],
) -> WidgetAdhkarSessionState {
    match stored {
        Some(s) if s.period == period && s.day == day && s.index < repeat_counts.len() => s.clone(),
        _ => fresh_widget_adhkar_session(period, day, repeat_counts),
    }
}

/// Pure reducer for `AdhkarWidget` interactive buttons (`AdhkarSessionLogic.apply`),
/// returning the updated session and an optional completion event emitted once on completion.
pub fn reduce_widget_adhkar_session(
    current: &WidgetAdhkarSessionState,
    action: WidgetAdhkarSessionAction,
    repeat_counts: &[u32],
    super_id: &str,
    now_ms: i64,
) -> (
    WidgetAdhkarSessionState,
    Option<WidgetAdhkarSessionCompletion>,
) {
    if action == WidgetAdhkarSessionAction::Restart {
        return (
            fresh_widget_adhkar_session(current.period, &current.day, repeat_counts),
            None,
        );
    }
    if current.completed {
        return (current.clone(), None);
    }

    let mut next = current.clone();
    next.started_at_ms = Some(current.started_at_ms.unwrap_or(now_ms));

    match action {
        WidgetAdhkarSessionAction::Next => advance_adhkar_session(&mut next, repeat_counts),
        WidgetAdhkarSessionAction::Count => {
            if current.remaining > 1 {
                next.remaining = current.remaining.saturating_sub(1);
            } else {
                advance_adhkar_session(&mut next, repeat_counts);
            }
        }
        WidgetAdhkarSessionAction::Prev => {
            if next.index > 0 {
                next.index -= 1;
                next.remaining = repeat_counts.get(next.index).copied().unwrap_or(1).max(1);
            }
        }
        WidgetAdhkarSessionAction::Restart => {}
    }

    let completion = if !current.completed && next.completed {
        Some(WidgetAdhkarSessionCompletion {
            category: super_id.to_owned(),
            duration_ms: now_ms.saturating_sub(next.started_at_ms.unwrap_or(now_ms)),
            dhikr_count: repeat_counts.len(),
            completed_at_ms: now_ms,
        })
    } else {
        None
    };

    (next, completion)
}

fn advance_adhkar_session(s: &mut WidgetAdhkarSessionState, repeat_counts: &[u32]) {
    if s.index + 1 >= repeat_counts.len() {
        s.completed = true;
        s.remaining = 0;
    } else {
        s.index += 1;
        s.remaining = repeat_counts.get(s.index).copied().unwrap_or(1).max(1);
    }
}

/// Computes the body-tap deep link for `AdhkarWidget` (`AdhkarSessionLogic.link`).
pub fn widget_adhkar_session_deep_link(
    super_id: &str,
    session: &WidgetAdhkarSessionState,
    dhikr_ids: &[String],
) -> String {
    if !session.completed
        && session.index > 0
        && let Some(id) = dhikr_ids.get(session.index)
    {
        return format!("{APP_URL_SCHEME}://adhkar/{super_id}?dhikr={id}");
    }
    format!("{APP_URL_SCHEME}://adhkar/{super_id}")
}
