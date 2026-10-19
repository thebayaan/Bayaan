// @ai
// Signals snapshot section `card` — NOT BUILT YET (planning/signals-phase1-design.md).
export const name = 'card';
export const required = true;
export const schema = {type: 'null'};

export async function collect() {
  return {status: 'pending', source: 'not built yet', data: null, notes: ['This section is not built yet.']};
}
