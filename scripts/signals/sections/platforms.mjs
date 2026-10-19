// @ai
// Signals snapshot section `platforms` — NOT BUILT YET (planning/signals-phase1-design.md).
export const name = 'platforms';
export const required = false;
export const after = ['active', 'stores', 'v1Backend'];
export const schema = {type: 'null'};

export async function collect() {
  return {status: 'pending', source: 'not built yet', data: null, notes: ['This section is not built yet.']};
}
