// @ai
//
// scripts/__tests__/work-gates.test.mjs
// -------------------------------------
// Graph v2 Gates 1 and 2: the work-order block, the close note, the records rule,
// the size rules of work-start, and the PR contract (scripts/pr-contract.mjs).
//
// Run:  node --test scripts/__tests__/work-gates.test.mjs

import {test} from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {
  CLOSE_NOTE_MARKER,
  isRecordsPath,
  parseCloseNote,
  parseDeviceCases,
  parseVerificationBlock,
  parseWorkOrderBlock,
  renderCloseNote,
  upsertWorkOrderBlock,
  validateWorkOrder,
} from '../work-lib.mjs';
import {checkSizeRules, hasOwnerGo} from '../work-start.mjs';
import {
  casesForRange,
  casePlatforms,
  devicePlatform,
  evaluate,
  parsePlan,
  pathTokens,
  requiredCases,
  tokenMatches,
  trainReasons,
} from '../pr-contract.mjs';

const REPO = fileURLToPath(new URL('../..', import.meta.url));
const read = rel => readFileSync(join(REPO, rel), 'utf8');
const plan = parsePlan(read('docs/operations/regression-test-plan.md'));
const policy = JSON.parse(read('docs/operations/auto-sprint-policy.json'));

const ORDER = {
  size: 'S',
  holder: 'local_abc-123',
  branch: 'qariah/x',
  worktree: '/w/x',
  files: 'components/x.tsx',
  devices: 'none',
  upstream: 'qariah-only — none',
  scope: 'fix the label',
};

// --- the work order --------------------------------------------------------

test('a work-order block round-trips through upsert and parse', () => {
  const body = upsertWorkOrderBlock('Intro text.', ORDER);
  assert.deepEqual(parseWorkOrderBlock(body), ORDER);
  assert.equal(validateWorkOrder(parseWorkOrderBlock(body)).ok, true);
  // A second upsert replaces the block; the intro and a later section stay.
  const again = upsertWorkOrderBlock(`${body}\n## Notes\nkeep me`, {
    ...ORDER,
    branch: 'qariah/y',
  });
  assert.equal(parseWorkOrderBlock(again).branch, 'qariah/y');
  assert.equal(again.match(/### Work order/g).length, 1);
  assert.match(again, /^Intro text\./);
  assert.match(again, /## Notes\nkeep me/);
});

test('validateWorkOrder names each bad field', () => {
  const r = validateWorkOrder({
    ...ORDER,
    size: 'XL',
    devices: 'pixel9',
    upstream: 'maybe — x',
  });
  assert.equal(r.ok, false);
  assert.ok(r.errors.some(e => /size "XL"/.test(e)));
  assert.ok(r.errors.some(e => /pixel9/.test(e)));
  assert.ok(r.errors.some(e => /upstream "maybe"/.test(e)));
  assert.ok(
    validateWorkOrder({...ORDER, branch: ''}).errors.some(e =>
      /branch/.test(e),
    ),
  );
});

test('size rules: S needs one line; M needs a valid Scope issue; L needs a proposal and go', () => {
  assert.equal(checkSizeRules({size: 'S', scope: 'one line'}).ok, true);
  assert.equal(checkSizeRules({size: 'S', scope: ''}).ok, false);
  assert.equal(checkSizeRules({size: 'M', scope: '#5'}).ok, false);
  const scoped = {
    number: 5,
    body: [
      '### Scope',
      '- Source: issue #5',
      '- Kind: feature',
      '- Goal: a goal',
      '- Change: a change',
      '- Files: components/x.tsx',
      '- Acceptance: it shows',
      '- Test: jest components/x.test.tsx',
      '- Size: M',
      '- Risk: low',
    ].join('\n'),
  };
  assert.equal(
    checkSizeRules({size: 'M', scope: '#5', scopeIssue: scoped}).ok,
    true,
  );
  const big = {...scoped, body: scoped.body.replace('Size: M', 'Size: L')};
  assert.equal(
    checkSizeRules({size: 'M', scope: '#5', scopeIssue: big}).ok,
    false,
  );
  const l = checkSizeRules({size: 'L', scope: '#5', scopeIssue: big});
  assert.equal(l.ok, false); // no proposal
  const l2 = checkSizeRules({
    size: 'L',
    scope: '#5',
    scopeIssue: big,
    proposal: 'https://claude.ai/artifact/x',
    comments: [],
  });
  assert.equal(l2.ok, true);
  assert.equal(l2.waitForGo, true);
  const go = [{author: {login: 'omar-zarka'}, body: 'go'}];
  assert.equal(
    checkSizeRules({
      size: 'L',
      scope: '#5',
      scopeIssue: big,
      proposal: 'https://x',
      comments: go,
    }).waitForGo,
    false,
  );
});

test('only the owner can say go', () => {
  assert.equal(
    hasOwnerGo([{author: {login: 'omar-zarka'}, body: 'Go ahead'}]),
    true,
  );
  assert.equal(hasOwnerGo([{author: {login: 'someone'}, body: 'go'}]), false);
  assert.equal(
    hasOwnerGo([{author: {login: 'omar-zarka'}, body: 'no, do not go'}]),
    false,
  );
});

// --- the records rule (one rule for the hook and pr-contract) -----------------

test('records paths', () => {
  for (const p of [
    'docs/operations/x.md',
    'docs/operations/lessons.ndjson',
    'planning/digests/2026-11-26.md',
    'TECH_DEBT.md',
    'DIVERGENCE_LEDGER.md',
    'HANDOFF.md',
    'docs/operations/system-map.html',
  ])
    assert.equal(isRecordsPath(p), true, p);
  for (const p of [
    'CLAUDE.md',
    'docs/operations/auto-sprint-policy.json',
    'docs/operations/active-rollout.json',
    'docs/../scripts/x.mjs',
    'scripts/work-start.mjs',
    'planning/x.sh',
    'components/x.tsx',
    'README.md',
    '',
  ])
    assert.equal(isRecordsPath(p), false, p);
});

test('the edit hook and pr-contract use the same records rule', () => {
  const hook = read('.claude/hooks/qariah-work-order.mjs');
  const contract = read('scripts/pr-contract.mjs');
  assert.match(hook, /isRecordsPath/);
  assert.match(hook, /scripts', 'work-lib\.mjs'/);
  assert.match(contract, /isRecordsPath,[\s\S]*from '\.\/work-lib\.mjs'/);
});

// --- the close note -------------------------------------------------------

test('the close note has the contract format, and parses back', () => {
  const note = renderCloseNote({
    outcome: 'DONE',
    prs: [1201, '#1202'],
    wentWrong: ['the build ran out of disk', 'a flaky jest test'],
    interventions: {count: 2, why: ['approve L', 'sign in']},
    lesson: 'clear DerivedData first',
  });
  assert.equal(
    note,
    [
      CLOSE_NOTE_MARKER,
      'outcome: DONE',
      'prs: #1201, #1202',
      'went-wrong: the build ran out of disk',
      '  a flaky jest test',
      'owner-interventions: 2 — approve L',
      '  sign in',
      'lesson: clear DerivedData first',
      '',
    ].join('\n'),
  );
  assert.deepEqual(parseCloseNote(`text before\n${note}`), {
    outcome: 'DONE',
    prs: [1201, 1202],
    wentWrong: ['the build ran out of disk', 'a flaky jest test'],
    ownerInterventions: {count: 2, why: ['approve L', 'sign in']},
    lesson: 'clear DerivedData first',
  });
  const empty = renderCloseNote({outcome: 'BLOCKED'});
  assert.match(empty, /^prs: none$/m);
  assert.match(empty, /^went-wrong: none$/m);
  assert.match(empty, /^owner-interventions: 0 — none$/m);
  assert.match(empty, /^lesson: none$/m);
  assert.deepEqual(parseCloseNote(empty).wentWrong, []);
  assert.equal(parseCloseNote('no marker'), null);
  assert.throws(() => renderCloseNote({outcome: 'OK'}));
  assert.throws(() =>
    renderCloseNote({outcome: 'DONE', wentWrong: ['a', 'b', 'c', 'd']}),
  );
  assert.throws(() =>
    renderCloseNote({outcome: 'DONE', interventions: {count: 1, why: []}}),
  );
});

// --- the area map ------------------------------------------------------------

test('the plan parses: the map rows and the catalog', () => {
  assert.ok(plan.rows.length >= 40, `rows ${plan.rows.length}`);
  assert.ok(Object.keys(plan.cases).length >= 150);
  assert.equal(plan.cases['PLY-01'].area, 'PLY');
  assert.match(plan.cases['PLY-01'].when, /Stage/);
});

test('path tokens: notes in parentheses are not paths; (not …) excludes', () => {
  const t = pathTokens(
    '`app/(tabs)/(a.home)/` (not `reciter/`), `i18n/` (the other files: `index.ts`, `format.ts`)',
  );
  assert.deepEqual(t.include, ['app/(tabs)/(a.home)/', 'i18n/']);
  assert.deepEqual(t.exclude, ['reciter/']);
  assert.equal(tokenMatches('config/branding.*', 'config/branding.js'), true);
  assert.equal(
    tokenMatches('config/branding.*', 'config/branding/x.js'),
    false,
  );
  assert.equal(
    tokenMatches('hooks/usePlayer*.ts', 'hooks/usePlayerQueue.ts'),
    true,
  );
  assert.equal(
    tokenMatches(
      'withQariahAndroidShortcuts.js',
      'plugins/withQariahAndroidShortcuts.js',
    ),
    true,
  );
  assert.equal(tokenMatches('homeRowConfig', 'homeRowConfig'), false);
});

test('changed paths map to cases; scripts and docs map to none', () => {
  assert.deepEqual(
    requiredCases(
      ['scripts/x.mjs', 'docs/a.md', '.github/workflows/a.yml'],
      plan,
    ).agent,
    [],
  );
  const ply = requiredCases(['components/player/Foo.tsx'], plan);
  assert.ok(ply.agent.includes('PLY-01'));
  assert.ok(ply.agent.every(id => plan.cases[id].area === 'PLY'));
  const home = requiredCases(['app/(tabs)/(a.home)/index.tsx'], plan);
  assert.ok(home.agent.some(id => id.startsWith('LST-')));
  assert.ok(!home.agent.some(id => id.startsWith('RCP-')));
  const reciter = requiredCases(['app/(tabs)/(a.home)/reciter/x.tsx'], plan);
  assert.ok(reciter.agent.some(id => id.startsWith('RCP-')));
  assert.ok(
    !reciter.agent.some(id => id.startsWith('LST-')),
    'the (not reciter/) exclude',
  );
  const i18n = requiredCases(['i18n/index.ts'], plan);
  assert.ok(i18n.hits[0].areas.includes('I18N'));
  assert.ok(
    !requiredCases(['services/x/index.ts'], plan).agent.length,
    'a bare index.ts note matches nothing',
  );
  // No Stage 1 or Stage 3 case is required per PR.
  for (const id of ply.agent) assert.match(plan.cases[id].when, /Stage 2/);
});

// --- train paths ---------------------------------------------------------------

test('train paths', () => {
  const base = {branch: 'qariah/x', policy};
  assert.deepEqual(trainReasons({...base, files: ['scripts/a.mjs']}), []);
  assert.equal(trainReasons({...base, files: ['ios/Podfile.lock']}).length, 1);
  assert.equal(
    trainReasons({...base, files: ['android/app/build.gradle']}).length,
    1,
  );
  assert.equal(
    trainReasons({...base, files: ['services/auth/x.ts']}).length,
    1,
  );
  assert.equal(
    trainReasons({...base, files: ['config/featureFlags.ts']}).length,
    1,
  );
  const pkg = d => JSON.stringify({scripts: {a: d}, dependencies: {x: '1'}});
  assert.deepEqual(
    trainReasons({
      ...base,
      files: ['package.json'],
      pkgBase: pkg('1'),
      pkgHead: pkg('2'),
    }),
    [],
    'a scripts-only package.json change is not a train path',
  );
  assert.equal(
    trainReasons({
      ...base,
      files: ['package.json'],
      pkgBase: JSON.stringify({dependencies: {x: '1'}}),
      pkgHead: JSON.stringify({dependencies: {x: '2'}}),
    }).length,
    1,
  );
  assert.equal(
    trainReasons({...base, branch: 'chore/upstream-sync-2026-11-30', files: []})
      .length,
    1,
  );
  assert.equal(
    trainReasons({...base, labels: ['upstream-sync'], files: []}).length,
    1,
  );
});

// --- the contract ---------------------------------------------------------------

const block = o =>
  [
    '## Summary',
    'text',
    '',
    '### Verification',
    '',
    `Work order: ${o.order ?? '#77'}`,
    `Size: ${o.size ?? 'S'}`,
    `Upstream: ${o.upstream ?? 'qariah-only — none'}`,
    `Tier 0/1: ${o.tier ?? 'node scripts/ci-local.mjs --pr — PASS'}`,
    `Device cases: ${o.cases ?? 'none'}`,
    `Owner cases: ${o.owner ?? 'none'}`,
    `Lane: ${o.lane ?? 'session'}`,
  ].join('\n');
const issue = (o = {}) => ({
  number: 77,
  state: 'open',
  labels: [{name: 'work-order'}],
  body: upsertWorkOrderBlock('', {...ORDER, ...o}),
});
const run = (o = {}) =>
  evaluate({
    body: block(o),
    files: o.files ?? ['scripts/a.mjs'],
    branch: o.branch ?? 'qariah/x',
    labels: [],
    issue: o.issue === undefined ? issue() : o.issue,
    policy,
    plan,
  });

test('a green contract', () => {
  const r = run();
  assert.deepEqual(r.errors, []);
  assert.equal(r.ok, true);
});

test('no Verification block fails', () => {
  const r = evaluate({body: 'no block', files: [], branch: 'b', policy, plan});
  assert.equal(r.ok, false);
  assert.match(r.errors[0], /no `### Verification` block/);
});

test('the template block parses', () => {
  const v = parseVerificationBlock(read('.github/PULL_REQUEST_TEMPLATE.md'));
  assert.deepEqual(Object.keys(v).sort(), [
    'device cases',
    'lane',
    'owner cases',
    'size',
    'tier 0/1',
    'upstream',
    'work order',
  ]);
});

test('work order checks: open, label, branch, size', () => {
  assert.ok(
    run({issue: {...issue(), state: 'closed'}}).errors.some(e =>
      /not open/.test(e),
    ),
  );
  assert.ok(
    run({issue: {...issue(), labels: []}}).errors.some(e => /no label/.test(e)),
  );
  assert.ok(
    run({issue: issue({branch: 'qariah/other'})}).errors.some(e =>
      /names branch/.test(e),
    ),
  );
  assert.ok(run({size: 'M'}).errors.some(e => /differs from the size/.test(e)));
  assert.ok(run({issue: null}).errors.some(e => /does not exist/.test(e)));
  assert.ok(run({order: '77'}).errors.some(e => /not #<n> or records/.test(e)));
});

test('a records PR changes records paths only', () => {
  const ok = run({
    order: 'records',
    size: 'records',
    files: ['docs/a.md', 'TECH_DEBT.md'],
  });
  assert.equal(ok.ok, true, ok.errors.join('\n'));
  const bad = run({
    order: 'records',
    size: 'records',
    files: ['docs/a.md', 'scripts/x.mjs'],
  });
  assert.ok(
    bad.errors.some(
      e => /records paths only/.test(e) && /scripts\/x\.mjs/.test(e),
    ),
  );
  assert.ok(
    run({order: 'records', size: 'S', files: ['docs/a.md']}).errors.some(e =>
      /Size must be records/.test(e),
    ),
  );
});

test('device cases: fewer than the map computes fails; NOT RUN with a reason counts', () => {
  const files = ['components/player/Foo.tsx'];
  const need = requiredCases(files, plan).agent;
  const none = run({files});
  assert.ok(none.errors.some(e => /does not list/.test(e)));
  const all = need.map(id => `${id} pixel3 NOT RUN — no device`).join('; ');
  // Under Lane: train, NOT RUN with a reason passes: the train runs the cases.
  assert.deepEqual(run({files, cases: all, lane: 'train'}).errors, []);
  const noReason = need.map(id => `${id} pixel3 NOT RUN`).join('; ');
  assert.ok(
    run({files, cases: noReason}).errors.some(e => /no reason/.test(e)),
  );
  const p0 = Object.values(plan.cases).find(
    c => /P0/.test(c.pri) && c.area === 'PLY',
  );
  const withFail = need
    .map(id => `${id} pixel3 ${id === p0.id ? 'FAIL' : 'PASS'}`)
    .join('; ');
  assert.ok(
    run({files, cases: withFail}).errors.some(e =>
      /P0 case and it FAILED/.test(e),
    ),
  );
  assert.ok(
    run({cases: 'garbage text'}).errors.some(e => /is not `<case id>/.test(e)),
  );
});

test('lane: a train path needs Lane train', () => {
  assert.ok(
    run({files: ['ios/Podfile.lock']}).errors.some(e =>
      /Lane must be train/.test(e),
    ),
  );
  assert.deepEqual(
    run({files: ['ios/Podfile.lock'], lane: 'train'}).errors,
    [],
  );
  assert.ok(run({lane: 'fast'}).errors.some(e => /Lane "fast"/.test(e)));
});

test('tier and upstream forms', () => {
  assert.ok(
    run({tier: 'npm test — FAIL'}).errors.some(e => /Tier 0\/1 failed/.test(e)),
  );
  assert.ok(run({tier: 'npm test'}).errors.some(e => /must be/.test(e)));
  assert.ok(run({upstream: 'yes'}).errors.some(e => /Upstream "yes"/.test(e)));
});

test('device-case line parse', () => {
  assert.deepEqual(parseDeviceCases('none'), []);
  assert.deepEqual(
    parseDeviceCases('PLY-01 pixel3 PASS; MSH-02 iphone NOT RUN — no device'),
    [
      {id: 'PLY-01', device: 'pixel3', status: 'PASS', reason: ''},
      {id: 'MSH-02', device: 'iphone', status: 'NOT RUN', reason: 'no device'},
    ],
  );
});

test('the cases command for the train: areas, cases and platforms of a range', () => {
  const r = casesForRange(
    ['components/player/Foo.tsx', 'scripts/x.mjs'],
    plan,
    policy,
  );
  assert.deepEqual(r.areas, ['PLY']);
  assert.ok(r.cases.length > 0);
  for (const c of r.cases) {
    assert.equal(c.area, 'PLY');
    if (/P0/.test(c.pri)) assert.deepEqual(c.platforms, ['android', 'ios']);
  }
  assert.deepEqual(casePlatforms({pri: 'P1', who: 'agent (iPad simulator)'}), [
    'ios',
  ]);
  assert.deepEqual(casePlatforms({pri: 'P2', who: 'agent'}), ['android']);
  assert.deepEqual(
    casesForRange(['ios/Podfile.lock'], plan, policy).train.length,
    1,
  );
});

test('a P0 case NOT RUN on a platform fails Lane: session, and passes Lane: train (#1177)', () => {
  const files = ['components/player/Foo.tsx'];
  const need = requiredCases(files, plan).agent;
  const p0 = need.filter(id => /P0/.test(plan.cases[id].pri));
  assert.ok(p0.length > 0, 'the player area has a P0 agent case');
  // Each P0 case PASS on Android, NOT RUN on the iPhone; the other cases PASS on Android.
  const line = need
    .flatMap(id =>
      /P0/.test(plan.cases[id].pri)
        ? [
            `${id} pixel3 PASS`,
            `${id} iphone NOT RUN — the test iPhone was offline`,
          ]
        : [`${id} pixel3 PASS`],
    )
    .join('; ');
  const session = run({files, cases: line});
  for (const id of p0)
    assert.ok(
      session.errors.some(
        e =>
          e.includes(id) &&
          /no PASS on ios/.test(e) &&
          /Set `Lane: train`/.test(e),
      ),
      `${id}: ${session.errors.join('\n')}`,
    );
  assert.deepEqual(run({files, cases: line, lane: 'train'}).errors, []);
  // A P0 case that is listed on one platform only is missing on the other.
  const oneSide = need.map(id => `${id} pixel3 PASS`).join('; ');
  assert.ok(
    run({files, cases: oneSide}).errors.some(e => /not listed there/.test(e)),
  );
  // PASS on both platforms (the simulator counts as iOS) is green under Lane: session.
  const both = need
    .flatMap(id =>
      /P0/.test(plan.cases[id].pri)
        ? [`${id} a10s PASS`, `${id} ios-sim PASS`]
        : [`${id} pixel3 PASS`],
    )
    .join('; ');
  assert.deepEqual(run({files, cases: both}).errors, []);
  // A P1 case NOT RUN with a reason still passes under Lane: session.
  const p1 = need.find(id => !/P0/.test(plan.cases[id].pri));
  if (p1) {
    const withP1 = both.replace(
      `${p1} pixel3 PASS`,
      `${p1} pixel3 NOT RUN — no device`,
    );
    assert.deepEqual(run({files, cases: withP1}).errors, []);
  }
});

test('device names map to platforms', () => {
  assert.equal(devicePlatform('pixel3'), 'android');
  assert.equal(devicePlatform('a10s'), 'android');
  assert.equal(devicePlatform('android-emulator'), 'android');
  assert.equal(devicePlatform('iphone'), 'ios');
  assert.equal(devicePlatform('ios-sim'), 'ios');
  assert.equal(devicePlatform('laptop'), null);
});
