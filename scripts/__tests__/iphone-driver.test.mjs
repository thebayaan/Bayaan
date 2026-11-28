// Tests of the test iPhone driver (TECH_DEBT #299): the Maestro selector rules on a
// WebDriverAgent screen tree, and the flow parser. No device is necessary.
import {test} from 'node:test';
import assert from 'node:assert/strict';
import {
  flatten,
  screenOf,
  findAll,
  findOne,
  isOnScreen,
  resolvePoint,
  fullMatch,
} from '../iphone/lib/hierarchy.mjs';
import {parseFlow, commandOf} from '../iphone/lib/flow-runner.mjs';
import {flowsForCase, isAndroidOnly, iosFlows} from '../iphone/run.mjs';
import {readFileSync, readdirSync} from 'node:fs';
import {join, dirname, basename} from 'node:path';
import {fileURLToPath} from 'node:url';

const rect = (x, y, width, height) => ({x, y, width, height});

// A small tree in the WebDriverAgent JSON form.
const tree = {
  type: 'XCUIElementTypeApplication',
  label: 'Qariah',
  rect: rect(0, 0, 393, 852),
  isAccessible: '0',
  children: [
    {
      type: 'XCUIElementTypeWindow',
      rect: rect(0, 0, 393, 852),
      children: [
        {
          type: 'XCUIElementTypeLink',
          label: 'Reciters',
          rect: rect(30, 150, 100, 90),
          isAccessible: '1',
        },
        {
          type: 'XCUIElementTypeLink',
          label: 'Surahs',
          rect: rect(145, 150, 100, 90),
          isAccessible: '1',
        },
        {
          type: 'XCUIElementTypeButton',
          rawIdentifier: 'recitation-card',
          label: 'Play At-Takwir by Ramla Hasan',
          rect: rect(300, 560, 120, 200),
          isAccessible: '1',
        },
        {
          type: 'XCUIElementTypeButton',
          rawIdentifier: 'recitation-card',
          label: "Play 'Abasa by Ramla Hasan",
          rect: rect(160, 560, 120, 200),
          isAccessible: '1',
        },
        {
          type: 'XCUIElementTypeOther',
          label: 'Listen tab',
          rect: rect(0, 760, 120, 60),
          children: [
            {
              type: 'XCUIElementTypeStaticText',
              label: ', Listen',
              rect: rect(20, 770, 80, 30),
            },
          ],
        },
        {
          type: 'XCUIElementTypeSwitch',
          label: 'Friday Al-Kahf reminder',
          value: '1',
          rect: rect(10, 400, 370, 44),
        },
        {
          type: 'XCUIElementTypeSwitch',
          label: 'New features',
          value: '0',
          isEnabled: '0',
          rect: rect(10, 450, 370, 44),
        },
        {
          type: 'XCUIElementTypeButton',
          label: 'Below the fold',
          rect: rect(10, 1200, 100, 44),
        },
        {
          type: 'XCUIElementTypeButton',
          label: 'Hidden',
          isVisible: '0',
          rect: rect(10, 300, 100, 44),
        },
      ],
    },
  ],
};

const nodes = flatten(tree);
const screen = screenOf(nodes);

test('flatten keeps every element and reads the fields', () => {
  assert.equal(nodes.length, 12);
  assert.deepEqual(screen, rect(0, 0, 393, 852));
  const card = nodes.find(n => n.id === 'recitation-card');
  assert.equal(card.type, 'XCUIElementTypeButton');
  assert.equal(card.accessible, true);
});

test('text is a full-match, case-insensitive regular expression (as in Maestro)', () => {
  assert.equal(findOne(nodes, 'reciters')?.label, 'Reciters');
  assert.equal(
    findOne(nodes, 'Recit'),
    null,
    'a part of the text does not match',
  );
  assert.equal(findOne(nodes, 'Recit.*')?.label, 'Reciters');
  assert.equal(findOne(nodes, {text: '.*Listen'})?.label, ', Listen');
});

test('id matches the identifier, and index picks in screen order', () => {
  const cards = findAll(nodes, {id: 'recitation-card'});
  assert.equal(cards.length, 2);
  assert.match(cards[0].label, /Abasa/, 'the left card is first');
  assert.match(
    findOne(nodes, {id: 'recitation-card', index: 1}).label,
    /Takwir/,
  );
  assert.equal(
    findOne(nodes, {id: 'recitation'}),
    null,
    'id is a full match too',
  );
});

test('only elements on screen match', () => {
  assert.equal(findOne(nodes, 'Below the fold'), null);
  assert.equal(findOne(nodes, 'Hidden'), null);
  assert.equal(
    isOnScreen(
      nodes.find(n => n.label === 'Reciters'),
      screen,
    ),
    true,
  );
});

test('a text match keeps the innermost element', () => {
  const hits = findAll(nodes, '.*Listen.*');
  assert.equal(hits.length, 1);
  assert.equal(hits[0].type, 'XCUIElementTypeStaticText');
});

test('enabled and checked filter the matches', () => {
  assert.equal(
    findOne(nodes, {text: 'Friday Al-Kahf reminder', checked: true})?.value,
    '1',
  );
  assert.equal(
    findOne(nodes, {text: 'Friday Al-Kahf reminder', checked: false}),
    null,
  );
  assert.equal(findOne(nodes, {text: 'New features', enabled: true}), null);
  assert.equal(
    findOne(nodes, {text: 'New features', enabled: false})?.label,
    'New features',
  );
});

test('a point resolves from percent or from points', () => {
  assert.deepEqual(resolvePoint('50%,32%', screen), {x: 196.5, y: 272.64});
  assert.deepEqual(resolvePoint('120, 300', screen), {x: 120, y: 300});
  assert.throws(() => resolvePoint('50%', screen));
});

test('fullMatch anchors an alternation as a whole', () => {
  const re = fullMatch('Skip|Skip( sign-in)? for now');
  assert.equal(re.test('Skip'), true);
  assert.equal(re.test('Skip sign-in for now'), true);
  assert.equal(re.test('Skip all'), false);
});

test('parseFlow reads the config and the commands', () => {
  const flow = parseFlow(
    'appId: com.qariah.app\ntags:\n  - smoke\n---\n- launchApp:\n    clearState: true\n- hideKeyboard\n- tapOn: "Reciters"\n',
  );
  assert.equal(flow.config.appId, 'com.qariah.app');
  assert.equal(flow.commands.length, 3);
  assert.deepEqual(commandOf(flow.commands[0]), [
    'launchApp',
    {clearState: true},
  ]);
  assert.deepEqual(commandOf(flow.commands[1]), ['hideKeyboard', null]);
  assert.deepEqual(commandOf(flow.commands[2]), ['tapOn', 'Reciters']);
});

test('flowsForCase reads the Maestro column of the case catalog', () => {
  const catalog = [
    '| QP-01 → UPG-01, UPG-06 | Install. | Listen shows. | P0 | both | `smoke/00-launch.yaml` | Stage 1 |',
    '| QP-09 → MSH-01 | Mushaf. | Text. | P0 | both | `smoke/03-mushaf-open.yaml`, `regression/mushaf/mushaf-open-reader.yaml` | Stage 1 |',
    '| QP-06 → BGA-01 | Lock. | Audio. | P0 | owner | — | Stage 1 |',
  ].join('\n');
  assert.match(
    flowsForCase('QP-01', catalog)[0],
    /\.maestro\/flows\/smoke\/00-launch\.yaml$/,
  );
  assert.equal(flowsForCase('QP-09', catalog).length, 2);
  assert.throws(() => flowsForCase('QP-06', catalog), /no Maestro flow/);
  assert.throws(
    () => flowsForCase('QP-99', catalog),
    /not in the case catalog/,
  );
});

test('splitTemplate keeps braces inside an expression', async () => {
  const {splitTemplate} = await import('../iphone/lib/flow-runner.mjs');
  assert.deepEqual(splitTemplate('${output.x = {ok: true}}'), [
    {expr: 'output.x = {ok: true}'},
  ]);
  assert.deepEqual(splitTemplate('a ${b} c'), [
    {text: 'a '},
    {expr: 'b'},
    {text: ' c'},
  ]);
  assert.deepEqual(splitTemplate('no template'), [{text: 'no template'}]);
});

// ---- tap by accessibility id (TECH_DEBT #352) ----

/**
 * A mock WebDriverAgent client: it records each HTTP call and answers from a small model of a
 * screen. `elements` maps an accessibility id to its rect; `source` is the tree of `/source`.
 */
async function mockWda({elements = {}, source = tree, windowSize} = {}) {
  const {Wda} = await import('../iphone/lib/wda.mjs');
  const calls = [];
  const wda = new Wda({udid: 'mock', baseUrl: 'http://mock'});
  wda.sessionId = 'S';
  wda.call = async (method, path, body) => {
    calls.push({method, path, body});
    if (path === '/source?format=json') return source;
    if (path.endsWith('/wda/alert/buttons')) return [];
    if (path.endsWith('/window/size'))
      return windowSize || {width: 393, height: 852};
    if (path.endsWith('/element') && body?.using === 'accessibility id') {
      if (!elements[body.value]) {
        const err = new Error('no such element');
        err.status = 404;
        throw err;
      }
      return {ELEMENT: `uuid-${body.value}`};
    }
    const rectPath = path.match(/\/element\/uuid-(.+)\/rect$/);
    if (rectPath) return elements[rectPath[1]];
    if (path.endsWith('/wda/tap')) return null;
    if (/\/element\/uuid-.+\/name$/.test(path)) return 'XCUIElementTypeButton';
    const labelPath = path.match(/\/element\/uuid-(.+)\/attribute\/label$/);
    if (labelPath) return `Label of ${labelPath[1]}`;
    throw new Error(`unexpected call ${method} ${path}`);
  };
  return {wda, calls};
}

const treeReads = calls =>
  calls.filter(c => c.path === '/source?format=json').length;
const taps = calls => calls.filter(c => c.path.endsWith('/wda/tap'));

test('tap: an id selector taps with no tree request', async () => {
  const {wda, calls} = await mockWda({
    elements: {'search-button': rect(300, 60, 44, 44)},
  });
  const node = await wda.tap({id: 'search-button'}, {timeoutMs: 1000});
  assert.equal(treeReads(calls), 0);
  assert.deepEqual(taps(calls)[0].body, {x: 322, y: 82});
  assert.equal(node.id, 'search-button');
  assert.equal(node.type, 'XCUIElementTypeButton');
  assert.equal(node.label, 'Label of search-button');
  assert.deepEqual(node.rect, rect(300, 60, 44, 44));
});

test('tap: a text selector still reads the tree', async () => {
  const {wda, calls} = await mockWda();
  const node = await wda.tap('Surahs', {timeoutMs: 1000});
  assert.equal(treeReads(calls), 1);
  assert.equal(
    calls.filter(c => c.body?.using === 'accessibility id').length,
    0,
  );
  assert.equal(node.label, 'Surahs');
  assert.deepEqual(taps(calls)[0].body, {x: 195, y: 195});
});

test('tap: an id that the fast query misses falls back to the tree', async () => {
  const {wda, calls} = await mockWda({elements: {}});
  const node = await wda.tap({id: 'recitation-card'}, {timeoutMs: 1000});
  assert.equal(treeReads(calls), 1);
  assert.equal(node.id, 'recitation-card');
  assert.equal(taps(calls).length, 1);
});

test('tap: an id off screen or in the bottom band falls back to the tree', async () => {
  for (const r of [
    rect(30, 2000, 100, 40),
    rect(0, 0, 0, 0),
    rect(10, 780, 100, 40),
  ]) {
    const {wda, calls} = await mockWda({elements: {'recitation-card': r}});
    await wda.tap({id: 'recitation-card'}, {timeoutMs: 1000});
    assert.equal(treeReads(calls), 1, JSON.stringify(r));
  }
});

test('tap: a miss in both paths keeps the error text of the tree path', async () => {
  const {wda} = await mockWda({elements: {}});
  await assert.rejects(
    wda.tap({id: 'no-such-id'}, {timeoutMs: 1, intervalMs: 1}),
    /not visible after 1 ms: \{"id":"no-such-id"\}/,
  );
});

test('tap: a regular expression, an index or a second key needs the tree', async () => {
  const {Wda} = await import('../iphone/lib/wda.mjs');
  assert.equal(Wda.fastId({id: 'mini-player-bar'}), 'mini-player-bar');
  assert.equal(Wda.fastId({id: 'recitation-card', index: 0}), null);
  assert.equal(Wda.fastId({id: 'reciter-.*'}), null);
  assert.equal(Wda.fastId({id: 'a', text: 'b'}), null);
  assert.equal(Wda.fastId('Play'), null);
});

// #1007: a directory run on the iPhone skips a flow with the tag `android-only`.
const FLOWS = join(
  dirname(fileURLToPath(import.meta.url)),
  '../../.maestro/flows/regression',
);

test('isAndroidOnly reads the tags of the flow config', () => {
  const read = f => readFileSync(join(FLOWS, f), 'utf8');
  assert.equal(isAndroidOnly(read('settings/lite-mode.yaml')), true);
  assert.equal(isAndroidOnly(read('player/clear-cache-stops.yaml')), true);
  assert.equal(isAndroidOnly(read('listen/newly-added.yaml')), false);
  assert.equal(isAndroidOnly('appId: a\n---\n- launchApp\n'), false);
  assert.equal(
    isAndroidOnly('appId: a\ntags:\n  - ios-only\n---\n- launchApp\n'),
    false,
  );
});

test('iosFlows drops the android-only flows and keeps the order', () => {
  const dir = join(FLOWS, 'player');
  const all = readdirSync(dir)
    .filter(f => f.endsWith('.yaml'))
    .sort()
    .map(f => join(dir, f));
  const kept = iosFlows(all).map(f => basename(f));
  assert.ok(!kept.includes('clear-cache-stops.yaml'));
  assert.ok(!kept.includes('clear-cache-replay.yaml'));
  assert.equal(kept.length, all.length - 2);
  assert.deepEqual(kept, [...kept].sort());
});

// #1212: QP-05 leaves two pushed screens on the Listen tab: "All Surahs" with the search
// "Mulk" open (a Close button, no Back button), and "Browse Qariahs - Al-Mulk". QP-08 then
// looked for a recitation card on a pushed screen and failed. A fake stack of screens: each
// screen is a list of labels and ids. A tap on the selected tab pops the stack to its root,
// as on iOS; a tap on Back pops one screen.
async function fakeStack(screens) {
  const {popToRoot} = await import('../iphone/cases.mjs');
  const stack = [...screens];
  const taps = [];
  const wda = {
    async find(selector) {
      const top = stack[stack.length - 1];
      const hit =
        typeof selector === 'string'
          ? top.find(e => fullMatch(selector).test(e))
          : top.find(e => e === selector.id);
      return {node: hit ? {label: hit} : null};
    },
    async tapNode(node) {
      taps.push(node.label);
      if (node.label === 'Listen') stack.splice(1);
      else stack.pop();
    },
  };
  return {popToRoot, wda, stack, taps};
}

const ROOT = ['recitation-card', 'Listen'];
const ALL_SURAHS_SEARCH = ['All Surahs', 'Close', 'Listen'];
const BROWSE_AL_MULK = ['BackButton', 'Browse Qariahs - Al-Mulk', 'Listen'];

test('popToRoot taps the selected tab once: it pops to the root (#1212)', async () => {
  const {popToRoot, wda, stack, taps} = await fakeStack([
    ROOT,
    ALL_SURAHS_SEARCH,
    BROWSE_AL_MULK,
  ]);
  const n = await popToRoot(
    wda,
    {id: 'recitation-card'},
    {tab: '.*Listen', settleMs: 0},
  );
  assert.equal(n, 1);
  assert.deepEqual(taps, ['Listen']);
  assert.deepEqual(stack, [ROOT]);
});

test('popToRoot without a tab stops on a screen with no Back button', async () => {
  // The cause of #1212 after the first fix: Back alone cannot leave the search mode.
  const {popToRoot, wda, stack, taps} = await fakeStack([
    ROOT,
    ALL_SURAHS_SEARCH,
    BROWSE_AL_MULK,
  ]);
  assert.equal(await popToRoot(wda, {id: 'recitation-card'}, {settleMs: 0}), 1);
  assert.deepEqual(taps, ['BackButton']);
  assert.deepEqual(stack, [ROOT, ALL_SURAHS_SEARCH]);
});

test('popToRoot taps Back when the tab is not on screen', async () => {
  const {popToRoot, wda, stack, taps} = await fakeStack([
    ['recitation-card'],
    ['Back', 'All Surahs'],
    ['BackButton', 'Browse Qariahs - Al-Mulk'],
  ]);
  assert.equal(
    await popToRoot(
      wda,
      {id: 'recitation-card'},
      {tab: '.*Listen', settleMs: 0},
    ),
    2,
  );
  assert.deepEqual(taps, ['BackButton', 'Back']);
  assert.deepEqual(stack, [['recitation-card']]);
});

test('popToRoot does nothing on the root, and stops after maxPops', async () => {
  const root = await fakeStack([ROOT]);
  assert.equal(
    await root.popToRoot(
      root.wda,
      {id: 'recitation-card'},
      {tab: '.*Listen', settleMs: 0},
    ),
    0,
  );
  assert.deepEqual(root.taps, []);
  const deep = await fakeStack(
    Array.from({length: 8}, () => ['BackButton', 'Browse']),
  );
  assert.equal(
    await deep.popToRoot(
      deep.wda,
      {id: 'recitation-card'},
      {maxPops: 3, settleMs: 0},
    ),
    3,
  );
  assert.equal(deep.taps.length, 3);
});

// #1212: settings/notifications.yaml on the test iPhone. A hidden row gives SKIPPED, not a
// FAIL. After the force-quit, the flow leaves a Mushaf reader that the app opens again.
test('notifications.yaml: a hidden row cannot fail it; the relaunch leaves the reader', () => {
  const ROW = '.*Choose the notifications you get.*';
  const read = f => parseFlow(readFileSync(join(FLOWS, f), 'utf8')).commands;
  const commands = read('settings/notifications.yaml');
  let scrolls = 0;
  const walk = (list, inRowBranch) => {
    for (const entry of list) {
      const [name, args] = commandOf(entry);
      if (
        name === 'scrollUntilVisible' &&
        args.element === ROW &&
        !inRowBranch
      ) {
        scrolls += 1;
        assert.equal(args.optional, true, 'a scroll before the row check');
      }
      if (name === 'runFlow' && args && args.commands)
        walk(args.commands, inRowBranch || args.when?.visible === ROW);
    }
  };
  walk(commands, false);
  assert.equal(scrolls, 2);

  const branch = commands
    .map(commandOf)
    .find(([n, a]) => n === 'runFlow' && a.when?.visible === ROW)[1]
    .commands.map(commandOf);
  const relaunch = branch.findIndex(
    ([n, a]) => n === 'launchApp' && a.clearState === false,
  );
  assert.ok(relaunch > 0);
  assert.equal(branch[relaunch + 1][0], 'runFlow');
  assert.match(branch[relaunch + 1][1], /leave-restored-reader\.yaml$/);

  const sub = read('../../subflows/leave-restored-reader.yaml').map(commandOf);
  assert.equal(sub.length, 1);
  assert.equal(sub[0][1].when.platform, 'iOS');
});

test('the LST-06 range pattern matches the track line without case (#1007)', () => {
  // The matcher is not the cause of the LST-06 iOS failure: the pattern matches the text.
  assert.ok(
    fullMatch('.* • ayahs 1–141').test('Hafs • Murattal • Ayahs 1–141'),
  );
});
