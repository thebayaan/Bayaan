// @ai-generated
import 'intl-pluralrules';
import i18n, {type BackendModule, type PostProcessorModule} from 'i18next';
import {initReactI18next} from 'react-i18next';
import {currentLanguage} from './language';
import {localizeDigits} from './format';
import {
  defaultNS,
  hasBundledLocale,
  loadInitialResources,
  loadLanguageResources,
  namespaces,
  type Namespace,
} from './resources';
import {SOURCE_LANGUAGE, getLanguageConfig, isAppLanguage} from './languages';

const localizedDigits: PostProcessorModule = {
  type: 'postProcessor',
  name: 'localizedDigits',
  process: (value: string) => localizeDigits(value),
};

// Startup only loads `en` + `currentLanguage` via `loadInitialResources`.
// When `i18n.changeLanguage(...)` switches to another bundled locale (e.g.
// in tests or future runtime switching), this synchronous backend resolves
// that locale's namespaces lazily on demand.
const lazyLocaleBackend: BackendModule = {
  type: 'backend',
  init: () => undefined,
  read: (language, namespace, callback) => {
    if (isAppLanguage(language) && hasBundledLocale(language)) {
      const loaded = loadLanguageResources(language);
      callback(null, loaded[namespace as Namespace] ?? {});
      return;
    }
    callback(null, {});
  },
};

i18n
  .use(lazyLocaleBackend)
  .use(initReactI18next)
  .use(localizedDigits)
  .init({
    resources: loadInitialResources(currentLanguage),
    partialBundledLanguages: true,
    lng: currentLanguage,
    fallbackLng: SOURCE_LANGUAGE,
    ns: [...namespaces],
    defaultNS,
    initAsync: false,
    returnNull: false,
    // An empty value (a key not translated yet) falls back to English.
    returnEmptyString: false,
    interpolation: {escapeValue: false},
    postProcess:
      getLanguageConfig(currentLanguage).digits === 'latn'
        ? false
        : ['localizedDigits'],
    react: {useSuspense: false},
  });

export {currentLanguage};
export default i18n;
