// @ai-generated
//! Widget regressions: Ayah of the Day list.

use std::path::Path;

use bayaan_content::widget_car_planner::{
    StaticAyahEntry, WidgetBundleInput, build_complete_widget_bundle, bundled_ayat_of_the_day,
};
use bayaan_models::LocalTimeContext;

fn repo_file(path: &str) -> String {
    let root = Path::new(env!("CARGO_MANIFEST_DIR")).join("../../..");
    std::fs::read_to_string(root.join(path)).expect("repo file")
}

#[test]
fn ayah_of_the_day_uses_the_bundled_rn_list() {
    let rn: Vec<StaticAyahEntry> =
        serde_json::from_str(&repo_file("targets/widgets/ayat.json")).expect("RN ayat.json");
    assert_eq!(rn.len(), 390);
    assert_eq!(bundled_ayat_of_the_day(), rn);

    // Epoch day 20812, and 20812 mod 390 = 142.
    let time = LocalTimeContext {
        year: 2026,
        month: 12,
        day: 25,
        weekday: 6,
        hour: 9,
        minute: 0,
        tz_offset_seconds: 0,
    };
    let bundle =
        build_complete_widget_bundle(&WidgetBundleInput::default(), &time).expect("bundle");
    let today = bundle.situational.ayah_of_the_day.expect("ayah of the day");
    assert_eq!(today.ayah, rn[142]);
    assert_eq!(today.ayah.key, "21:35");
    assert_eq!(today.deep_link, "bayaan://quran/21?ayah=35");
}
