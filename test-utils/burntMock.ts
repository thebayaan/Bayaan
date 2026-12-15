// burnt ships untranspiled ESM and calls a native module. Tests that import
// anything that may show a toast (utils/toastUtils, through content sync's
// notices) get this stand-in; a test can still jest.mock('burnt') itself.
export const toast = jest.fn();
export const alert = jest.fn();
export const dismissAllAlerts = jest.fn();
