// @ai Qariah: do not link onnxruntime-react-native into the native builds.
// Only the recitation feature uses it, and Qariah turns that feature off
// (config/featureFlags.ts `recitation: false`). Its iOS pod also cannot
// download: download.onnxruntime.ai returns 404 since 2026-11-17.
// The JS imports it lazily (services/recitation/recitationEngine.ts and
// secondLook/model.ts), and recitationNativeModuleAbsent.test.ts checks that
// the Mushaf screen loads without the native module.
module.exports = {
  dependencies: {
    'onnxruntime-react-native': {
      platforms: {
        ios: null,
        android: null,
      },
    },
  },
};
