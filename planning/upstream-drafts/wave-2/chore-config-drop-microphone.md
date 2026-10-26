<!-- PR title: chore(config): drop the unused microphone permission; align two settings with the native files -->
<!-- Branch: chore/config-drop-microphone, base: develop -->
## Summary

Config hygiene in `app.config.js` and the committed native files. Two commits:

1. **Drop the microphone permission.** The app only plays audio, but it asks for the microphone on iOS (`NSMicrophoneUsageDescription`, with the purpose string "This app uses the microphone to play audio.") and on Android (`RECORD_AUDIO`).
2. **Align two settings with what ships.** Remove a `UIRequiresFullScreen: true` that has no effect, and pass `allowDynamicLocaleChangesAndroid: false` so the next prebuild does not change `MainActivity`'s `configChanges`.

You may prefer to make these config changes yourself; that is fine with me. Close this PR if so.

## 1. Microphone

Nothing in the app records. `git grep` on `develop` finds no `AudioRecorder`, `useAudioRecorder`, `requestRecordingPermissionsAsync`, `allowsRecording`, `RecordingPresets`, `playAndRecord`, `SFSpeech` or `MediaRecorder` outside the vendored `expo-audio` patch, and `ExpoAudioService.initialize()` sets a playback-only audio mode. `MicrophoneIcon` is the icon of the uploads screen.

Even so:

- iOS: `ios.infoPlist.NSMicrophoneUsageDescription` in `app.config.js`, and the same string in the committed `ios/Bayaan/Info.plist`.
- Android: `RECORD_AUDIO` in the committed `AndroidManifest.xml`. The `expo-audio` config plugin adds it by default (`recordAudioAndroid = true`). No library manifest in `node_modules` declares it.

So the store pages list a permission the app never uses, and the iOS purpose string does not describe a real use.

The fix:

- `expo-audio` plugin options `microphonePermission: false` (the plugin then deletes the key; with the option unset it writes its own default string "Allow $(PRODUCT_NAME) to access your microphone") and `recordAudioAndroid: false`.
- The `NSMicrophoneUsageDescription` entry leaves `ios.infoPlist`.
- The committed `Info.plist` and `AndroidManifest.xml` drop the two entries, so a build from the committed native projects matches the config.

## 2. Two settings that disagreed with the native files

- **`UIRequiresFullScreen: true`** in `ios.infoPlist`. Expo's built-in `withRequiresFullScreen` mod overwrites this key from `ios.requireFullScreen` (unset, so `false`). So the line never had an effect: the committed `Info.plist` has had `<false/>` since the first commit, and a prebuild also writes `false`. The iPad code expects multitasking (`utils/responsive.ts` trusts `Platform.isPad` "so split-view / Slide Over still report tablet"; `TabletPlayer` handles a "small split view"). The line said the opposite of what ships, so this PR removes it. The effective value does not change.
- **`expo-localization`**: the plugin defaults `allowDynamicLocaleChangesAndroid` to `true` (`withExpoLocalization.js`), which adds `locale|layoutDirection` to `MainActivity`'s `configChanges` on the next prebuild. The committed manifest has neither, so today Android recreates the activity on a system locale change. This PR passes `false`, so a prebuild keeps the manifest as it is. An in-app language change is not affected: it relaunches the process (`modules/bayaan-restart`, 03cd8ed6).

## How I checked the prebuild result

`npx expo config --type introspect` runs the config plugins without writing native files. Results on `develop` and on this branch:

| | `develop` | this branch |
|---|---|---|
| iOS `NSMicrophoneUsageDescription` | "This app uses the microphone to play audio." | absent |
| iOS `UIRequiresFullScreen` | `false` | `false` |
| Android `RECORD_AUDIO` | present | absent |
| Android `MainActivity` `configChanges` | `…\|assetsPaths\|locale\|layoutDirection` | `…\|assetsPaths` (same as the committed manifest) |

## Verification

- `expo config --type introspect`: see the table.
- `plutil -lint ios/Bayaan/Info.plist`: OK. `xmllint --noout` on the manifest: OK.
- `prettier --check app.config.js` (3.8.1, the lockfile version): clean. ESLint: clean.
- `npx tsc --noEmit` (with `NODE_OPTIONS=--max-old-space-size=8192`): no errors (no TypeScript change).
- No device build. I did not build or run Bayaan on iOS or Android, and I did not run `expo prebuild` or check a built APK with `aapt2 dump permissions`. A downstream fork carries the same three plugin options, and its committed `Info.plist` and manifest (the ones it builds from) have no microphone entry.

## Checklist

- [x] Ran prettier on all changed files
- [x] Ran `npx tsc --noEmit`: no new type errors
- [x] Branch targets `develop`
- [x] No `console.log` debug statements left in
- [x] AI assistance used: yes; `app.config.js` is already inside an `// @ai-start` / `// @ai-end` block

🤖 Generated with [Claude Code](https://claude.com/claude-code)
