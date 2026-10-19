// @ai
// Signals snapshot section `failures` — NOT BUILT YET (planning/signals-phase1-design.md).
export const name = 'failures';
export const required = false;
export const after = ['card'];
export const schema = {type: 'null'};

export async function collect() {
  return {status: 'pending', source: 'not built yet', data: null, notes: ['This section is not built yet.']};
}
