// @ai-generated
//! The catalogue refresh planner follows `services/dataService.ts`.

use bayaan_content::catalog_api_sync_plan;

#[test]
fn the_killswitch_is_only_named_when_the_api_can_be_used() {
    let killswitch = Some("https://cdn.test/killswitch.json");
    let plan = |base: Option<&str>, key: Option<&str>, last: Option<i64>| {
        catalog_api_sync_plan(base, key, killswitch, last, false, 10_000)
    };
    let api = Some("https://api.test");
    assert_eq!(plan(api, None, None).killswitch_url, None);
    assert_eq!(plan(api, Some(" "), None).killswitch_url, None);
    assert_eq!(plan(None, Some("key"), None).killswitch_url, None);
    assert_eq!(
        plan(api, Some("key"), None).killswitch_url.as_deref(),
        killswitch
    );
    // A reconnect asks it again before the interval is up.
    let early = plan(api, Some("key"), Some(9_000));
    assert!(!early.should_refresh_now);
    assert_eq!(early.killswitch_url.as_deref(), killswitch);
}
