const path = require('path');
const {getDefaultConfig} = require('expo/metro-config');

const config = getDefaultConfig(__dirname);

config.transformer.getTransformOptions = async () => ({
  transform: {
    inlineRequires: true,
  },
});

// Allow .db files to be bundled as assets
config.resolver.assetExts = config.resolver.assetExts ?? [];
config.resolver.assetExts.push('db');

// @ai-start
// Exclude the standalone Rust/Swift native/ tree (and any local Cargo, SwiftPM,
// or symlinked asset outputs inside it) from Metro crawling and watching.
const escapedNativeDir = path
  .resolve(__dirname, 'native')
  .split(path.sep)
  .map(segment => segment.replace(/[.*+?^${}()|[\]\\]/g, '\\$&'))
  .join('[\\\\/]');
const nativeDirPattern = new RegExp(`^${escapedNativeDir}(?:[\\\\/]|$)`);
const existingBlockList = config.resolver.blockList;
let baseBlockList = [];
if (Array.isArray(existingBlockList)) {
  baseBlockList = existingBlockList;
} else if (existingBlockList) {
  baseBlockList = [existingBlockList];
}
config.resolver.blockList = [
  ...baseBlockList,
  nativeDirPattern,
  /^native(?:[\\/]|$)/,
];
// @ai-end

// @tilawa/core only declares an "import" export condition, which Metro skips
// once Babel has turned imports into require() calls. Point it at the entry.
// @tilawa/core-v1 is the same package at 2.1.0 (the v2 engine), with
// the same exports, so its entries are pointed at in the same way.
const tilawaEntries = {
  '@tilawa/core': 'node_modules/@tilawa/core/dist/index.js',
  '@tilawa/core-v1': 'node_modules/@tilawa/core-v1/dist/index.js',
  '@tilawa/core-v1/react-native':
    'node_modules/@tilawa/core-v1/dist/react-native.js',
};
const defaultResolveRequest = config.resolver.resolveRequest;
config.resolver.resolveRequest = (context, moduleName, platform) => {
  const tilawaEntry = tilawaEntries[moduleName];
  if (tilawaEntry) {
    return {type: 'sourceFile', filePath: path.join(__dirname, tilawaEntry)};
  }
  return defaultResolveRequest
    ? defaultResolveRequest(context, moduleName, platform)
    : context.resolveRequest(context, moduleName, platform);
};

module.exports = config;
