module.exports = {
  root: true,
  extends: [
    '@react-native-community/eslint-config',
    'eslint:recommended',
    'plugin:@typescript-eslint/recommended',
    'plugin:react/recommended',
    'plugin:react-hooks/recommended',
    'prettier',
  ],
  parser: '@typescript-eslint/parser',
  plugins: ['@typescript-eslint', 'react', 'react-hooks', 'prettier'],
  rules: {
    'prettier/prettier': [
      'error',
      {
        arrowParens: 'avoid',
        bracketSameLine: true,
        bracketSpacing: false,
        singleQuote: true,
        trailingComma: 'all',
      },
    ],
    'react/prop-types': 'off',
    // Sprint 8 (TECH_DEBT #31, #35): catch the silent-bug class where a
    // component declares a prop in its TS interface but never destructures
    // / uses it, so callers pass values that get silently dropped. Found
    // in S7 post-close at components/ReciterImage.tsx — `imageUrl` was
    // declared + passed by every call site but never consumed → R2 photos
    // invisible on every reciter card. Upstream PR thebayaan/Bayaan#244
    // ships the same fix at the call site; this rule prevents recurrence.
    // S8.5 audit surfaced ~236 inherited findings (mostly `filled` on icon
    // components, `item` on FlatList renderItem children, etc.). Setting
    // to 'warn' until a triage sprint can audit each + fix → flip to
    // 'error'. Tracked as TECH_DEBT row #35.
    'react/no-unused-prop-types': 'warn',
    'react/react-in-jsx-scope': 'off',
    '@typescript-eslint/explicit-function-return-type': 'off',
    '@typescript-eslint/explicit-module-boundary-types': 'off',
    'no-use-before-define': 'off',
    'react-native/no-inline-styles': 'off',
    // "@typescript-eslint/no-use-before-define": ["error"],
    // Add this rule to allow ES module imports in the server file
    '@typescript-eslint/no-var-requires': 'off',
  },
  settings: {
    react: {
      version: 'detect',
    },
  },
};
