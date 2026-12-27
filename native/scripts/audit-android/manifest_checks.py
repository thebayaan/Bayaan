# @ai-generated
"""The checks of a manifest, the same for the sources and for a compiled package."""

from __future__ import annotations

from constants import (
    APP_LOCALES_SERVICE, BAYAAN_APPLICATION, BAYAAN_MEDIA_SERVICE, CAR_ARTWORK_PROVIDER,
    EXPECTED_APPLICATION_ID, EXPECTED_MIN_SDK, EXPECTED_TARGET_SDK, FILE_PROVIDER,
    FORBIDDEN_MANIFEST_COMPONENT_RE, FORBIDDEN_PERMISSION_RECITATION_OFF, FORBIDDEN_PERMISSIONS_ALWAYS,
    MAIN_ACTIVITY, MIN_VERSION_CODE, REMINDER_RECEIVER, REMINDER_RECEIVER_ACTIONS,
    REQUIRED_GLANCE_WIDGET_RECEIVERS, REQUIRED_PERMISSIONS,
    REQUIRED_WIDGET_CONFIG_ACTIVITIES, REQUIRED_WIDGET_INFRA_RECEIVERS, WIDGET_COMMAND_ACTIVITY,
    WORK_FGS_SERVICE,
)
from recorder import AuditRecorder
from manifest_parsers import _coerce_bool, _coerce_int, ComponentRecord, ManifestInfo

# ---------------------------------------------------------------------------
# Unified Manifest Verification
# ---------------------------------------------------------------------------

def verify_manifest_info(
    rec: AuditRecorder,
    info: ManifestInfo,
    label: str,
    *,
    is_compiled: bool,
    allow_recitation: bool,
) -> None:
    if is_compiled:
        if info.package_name == EXPECTED_APPLICATION_ID:
            rec.pass_(f"{label}: applicationId == {EXPECTED_APPLICATION_ID}")
        else:
            rec.fail(f"{label}: applicationId mismatch (expected {EXPECTED_APPLICATION_ID!r}, got {info.package_name!r})")

        if info.min_sdk == EXPECTED_MIN_SDK:
            rec.pass_(f"{label}: minSdk == {EXPECTED_MIN_SDK}")
        else:
            rec.fail(f"{label}: minSdk mismatch (expected {EXPECTED_MIN_SDK}, got {info.min_sdk!r})")

        if info.target_sdk == EXPECTED_TARGET_SDK:
            rec.pass_(f"{label}: targetSdk == {EXPECTED_TARGET_SDK}")
        else:
            rec.fail(f"{label}: targetSdk mismatch (expected {EXPECTED_TARGET_SDK}, got {info.target_sdk!r})")

        if info.version_code is not None and info.version_code >= MIN_VERSION_CODE:
            rec.pass_(f"{label}: versionCode == {info.version_code} (>= {MIN_VERSION_CODE})")
        else:
            rec.fail(f"{label}: versionCode must be >= {MIN_VERSION_CODE} (got {info.version_code!r})")

    if info.debuggable is True:
        rec.fail(f"{label}: android:debuggable='true' is FORBIDDEN in production Release")
    else:
        rec.pass_(f"{label}: android:debuggable is not true")

    if info.profileable:
        rec.fail(
            f"{label}: <profileable> is FORBIDDEN in production main/Release manifest "
            "(isolate strictly to src/benchmark/AndroidManifest.xml)"
        )
    else:
        rec.pass_(f"{label}: production manifest is non-profileable (origin/develop parity)")

    if info.uses_cleartext_traffic is True:
        rec.fail(f"{label}: android:usesCleartextTraffic='true' is FORBIDDEN in main/Release manifest")
    else:
        rec.pass_(f"{label}: android:usesCleartextTraffic is not true")

    if info.supports_rtl is True:
        rec.pass_(f"{label}: android:supportsRtl='true'")
    else:
        rec.fail(f"{label}: missing android:supportsRtl='true' (got {info.supports_rtl!r})")

    if info.locale_config:
        rec.pass_(f"{label}: android:localeConfig declared ({info.locale_config})")
    else:
        rec.fail(f"{label}: missing android:localeConfig on <application>")

    if info.application_name == BAYAAN_APPLICATION:
        rec.pass_(f"{label}: application android:name == {BAYAAN_APPLICATION}")
    else:
        rec.fail(f"{label}: application android:name mismatch (expected {BAYAAN_APPLICATION!r}, got {info.application_name!r})")

    missing_perms = [p for p in REQUIRED_PERMISSIONS if p not in info.permissions]
    if not missing_perms:
        rec.pass_(f"{label}: all {len(REQUIRED_PERMISSIONS)} required permissions declared")
    else:
        rec.fail(f"{label}: missing required permission(s)", missing_perms)

    forbidden_perms = list(FORBIDDEN_PERMISSIONS_ALWAYS)
    if not allow_recitation:
        forbidden_perms.append(FORBIDDEN_PERMISSION_RECITATION_OFF)
    present_forbidden_perms = [p for p in forbidden_perms if p in info.permissions]
    if not present_forbidden_perms:
        rec.pass_(
            f"{label}: ZERO forbidden permissions (SYSTEM_ALERT_WINDOW, exact alarms"
            + ("" if allow_recitation else ", RECORD_AUDIO")
            + ")"
        )
    else:
        rec.fail(f"{label}: forbidden permission(s) present", present_forbidden_perms)

    by_name: dict[str, ComponentRecord] = {c.name: c for c in info.components}

    bad_components = [
        f"{c.kind}:{c.name}" for c in info.components if FORBIDDEN_MANIFEST_COMPONENT_RE.search(c.name)
    ]
    if not bad_components:
        rec.pass_(f"{label}: ZERO forbidden manifest components (RN/Expo/ProcessPhoenix/Khatmah/legacy reminders and widgets)")
    else:
        rec.fail(f"{label}: forbidden manifest component(s) declared", bad_components)

    missing_widgets: list[str] = []
    malformed_widgets: list[str] = []
    for fqcn in REQUIRED_GLANCE_WIDGET_RECEIVERS:
        comp = by_name.get(fqcn)
        if comp is None or comp.kind != "receiver":
            missing_widgets.append(fqcn)
            continue
        if "android.appwidget.action.APPWIDGET_UPDATE" not in comp.actions:
            malformed_widgets.append(f"{fqcn} missing APPWIDGET_UPDATE action")
        if "android.appwidget.provider" not in comp.meta_data:
            malformed_widgets.append(f"{fqcn} missing android.appwidget.provider meta-data")
    if not missing_widgets and not malformed_widgets:
        rec.pass_(f"{label}: all 12 Glance widget receivers registered with APPWIDGET_UPDATE + provider meta-data")
    else:
        rec.fail(
            f"{label}: Glance widget receiver registration incomplete ({12 - len(missing_widgets)}/12 present)",
            [f"missing: {w}" for w in missing_widgets] + malformed_widgets,
        )

    missing_configs: list[str] = []
    malformed_configs: list[str] = []
    for fqcn in REQUIRED_WIDGET_CONFIG_ACTIVITIES:
        comp = by_name.get(fqcn)
        if comp is None or comp.kind != "activity":
            missing_configs.append(fqcn)
            continue
        if "android.appwidget.action.APPWIDGET_CONFIGURE" not in comp.actions:
            malformed_configs.append(f"{fqcn} missing APPWIDGET_CONFIGURE action")
    if not missing_configs and not malformed_configs:
        rec.pass_(f"{label}: all 5 APPWIDGET_CONFIGURE activities registered")
    else:
        rec.fail(
            f"{label}: widget configuration activity registration incomplete",
            [f"missing: {c}" for c in missing_configs] + malformed_configs,
        )

    missing_infra: list[str] = []
    if WIDGET_COMMAND_ACTIVITY not in by_name or by_name[WIDGET_COMMAND_ACTIVITY].kind != "activity":
        missing_infra.append(f"activity:{WIDGET_COMMAND_ACTIVITY}")
    for rx in REQUIRED_WIDGET_INFRA_RECEIVERS:
        if rx not in by_name or by_name[rx].kind != "receiver":
            missing_infra.append(f"receiver:{rx}")
    if not missing_infra:
        rec.pass_(f"{label}: WidgetCommandActivity, MidnightReceiver, and ContextClockReceiver registered")
    else:
        rec.fail(f"{label}: missing widget infrastructure component(s)", missing_infra)

    reminder = by_name.get(REMINDER_RECEIVER)
    if (
        reminder is not None
        and reminder.kind == "receiver"
        and reminder.exported is not True
        and all(action in reminder.actions for action in REMINDER_RECEIVER_ACTIONS)
    ):
        rec.pass_(f"{label}: ReminderReceiver registered (not exported; boot, update, clock and time zone)")
    else:
        rec.fail(f"{label}: ReminderReceiver missing or misconfigured (got {reminder!r})")

    car_prov = by_name.get(CAR_ARTWORK_PROVIDER)
    valid_car_auths = (
        {f"{EXPECTED_APPLICATION_ID}.bayaancar.artwork"}
        if is_compiled
        else {"${applicationId}.bayaancar.artwork", f"{EXPECTED_APPLICATION_ID}.bayaancar.artwork"}
    )
    if (
        car_prov is not None
        and car_prov.kind == "provider"
        and car_prov.authorities in valid_car_auths
        and car_prov.exported is True
    ):
        rec.pass_(f"{label}: CarArtworkProvider registered (authorities={car_prov.authorities}, exported=true)")
    else:
        rec.fail(f"{label}: CarArtworkProvider missing or misconfigured (got {car_prov!r})")

    media_svc = by_name.get(BAYAAN_MEDIA_SERVICE)
    media_fgs_ok = (
        media_svc is not None
        and media_svc.foreground_service_type is not None
        and (
            "mediaPlayback" in str(media_svc.foreground_service_type)
            or ((_coerce_int(media_svc.foreground_service_type) or 0) & 0x2) != 0
        )
    )
    has_car_meta = (
        "com.google.android.gms.car.application" in info.app_meta_data
        or (media_svc is not None and "com.google.android.gms.car.application" in media_svc.meta_data)
    )
    if (
        media_svc is not None
        and media_svc.kind == "service"
        and media_svc.exported is True
        and media_fgs_ok
        and "androidx.media3.session.MediaLibraryService" in media_svc.actions
        and "android.media.browse.MediaBrowserService" in media_svc.actions
        and has_car_meta
    ):
        rec.pass_(f"{label}: BayaanMediaService (exported=true, mediaPlayback) + Android Auto descriptor meta-data registered")
    else:
        rec.fail(f"{label}: BayaanMediaService or Android Auto descriptor incomplete (svc={media_svc!r}, has_car_meta={has_car_meta})")

    fp = by_name.get(FILE_PROVIDER)
    valid_fp_auths = (
        {f"{EXPECTED_APPLICATION_ID}.shareprovider"}
        if is_compiled
        else {"${applicationId}.shareprovider", f"{EXPECTED_APPLICATION_ID}.shareprovider"}
    )
    if fp is not None and fp.kind == "provider" and fp.authorities in valid_fp_auths and fp.exported is not True:
        rec.pass_(f"{label}: Share Card FileProvider registered (authorities={fp.authorities}, exported=false)")
    else:
        rec.fail(f"{label}: Share Card FileProvider missing, exported, or wrong authority (got {fp!r})")

    work_svc = by_name.get(WORK_FGS_SERVICE)
    work_fgs_ok = (
        work_svc is not None
        and work_svc.kind == "service"
        and work_svc.foreground_service_type is not None
        and (
            "dataSync" in str(work_svc.foreground_service_type)
            or ((_coerce_int(work_svc.foreground_service_type) or 0) & 0x1) != 0
        )
    )
    if work_fgs_ok:
        rec.pass_(f"{label}: WorkManager SystemForegroundService (dataSync) registered")
    else:
        rec.fail(f"{label}: WorkManager SystemForegroundService (dataSync) missing or wrong type (got {work_svc!r})")

    loc_svc = by_name.get(APP_LOCALES_SERVICE)
    loc_auto_val = loc_svc.meta_data.get("autoStoreLocales") if loc_svc is not None else None
    if loc_svc is not None and loc_svc.kind == "service" and _coerce_bool(loc_auto_val) is True:
        rec.pass_(f"{label}: AppLocalesMetadataHolderService (autoStoreLocales=true) registered")
    else:
        rec.fail(f"{label}: AppLocalesMetadataHolderService (autoStoreLocales=true) missing (got {loc_svc!r})")

    main_act = by_name.get(MAIN_ACTIVITY)
    if main_act is None:
        rec.fail(f"{label}: MainActivity ({MAIN_ACTIVITY}) missing from manifest")
    else:
        bad_schemes = [s for s in main_act.schemes if "exp" in s.lower()]
        bad_hosts = [h for h in main_act.hosts if h.lower() in ("hifz", "khatmah", "onboarding")]
        if "bayaan" in main_act.schemes and not bad_schemes and not bad_hosts:
            rec.pass_(f"{label}: MainActivity registers bayaan:// scheme with ZERO exp+/hifz/khatmah schemes")
        else:
            rec.fail(
                f"{label}: MainActivity URL scheme/host violation (schemes={sorted(main_act.schemes)}, bad_schemes={bad_schemes}, bad_hosts={bad_hosts})"
            )

        has_send = "android.intent.action.SEND" in main_act.actions
        has_send_multi = "android.intent.action.SEND_MULTIPLE" in main_act.actions
        has_audio_mime = "audio/*" in main_act.mime_types
        if has_send and has_send_multi and has_audio_mime:
            rec.pass_(f"{label}: MainActivity registers Share-In ACTION_SEND + ACTION_SEND_MULTIPLE (audio/*)")
        else:
            rec.fail(
                f"{label}: MainActivity Share-In audio/* intent-filters incomplete (SEND={has_send}, SEND_MULTIPLE={has_send_multi}, audio/*={has_audio_mime})"
            )
