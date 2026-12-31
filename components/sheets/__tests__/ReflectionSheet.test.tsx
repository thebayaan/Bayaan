// @ai-generated
/**
 * The inline card's reflection sheet asks before any close (Android's back,
 * a swipe, a backdrop tap) would throw away the comment being written, and
 * lets a comment's report form take Android's back first.
 */
import React, {act} from 'react';
import {Alert} from 'react-native';
import TestRenderer from 'react-test-renderer';
import type {SheetProps} from 'react-native-actions-sheet';

jest.mock('@/components/sheets/AdaptiveActionSheet', () => {
  const {View: MockView} = jest.requireActual('react-native');
  return {
    __esModule: true,
    default: ({children, ...props}: {children: React.ReactNode}) => (
      <MockView testID="sheet" {...props}>
        {children}
      </MockView>
    ),
  };
});
const mockHideSheet = jest.fn((..._args: unknown[]) => Promise.resolve());
jest.mock('react-native-actions-sheet', () => ({
  SheetManager: {hide: (...args: unknown[]) => mockHideSheet(...args)},
}));
jest.mock('@/components/sheets/SheetGestures', () => {
  const {View: MockView} = jest.requireActual('react-native');
  return {SheetScrollView: MockView};
});
jest.mock('@/hooks/useTheme', () => ({
  useTheme: () => ({
    theme: {
      colors: {text: '#111111', textSecondary: '#555555', background: '#fff'},
    },
  }),
}));
let mockReportBack = false;
/** Which mount of the view a test sees: a new post must get a new one. */
let mockMounts = 0;
jest.mock('@/components/reflections/ReflectionComments', () => {
  const {View: MockView} = jest.requireActual('react-native');
  const {useSheetBack} = jest.requireActual('@/components/sheets/sheetBack');
  return {
    ReflectionComments: (props: Record<string, unknown>) => {
      useSheetBack(() => mockReportBack);
      const [mount] = jest.requireActual('react').useState(() => ++mockMounts);
      return <MockView testID="comments" mount={mount} {...props} />;
    },
  };
});
jest.mock('@/components/reflections/ReflectionReportForm', () => {
  const {View: MockView} = jest.requireActual('react-native');
  return {
    ReflectionReportForm: (props: Record<string, unknown>) => {
      const [mount] = jest.requireActual('react').useState(() => ++mockMounts);
      return <MockView testID="report" mount={mount} {...props} />;
    },
  };
});

jest.mock('@/components/reflections/EditReflectionForm', () => {
  const {View: MockView} = jest.requireActual('react-native');
  return {
    EditReflectionForm: (props: Record<string, unknown>) => {
      const [mount] = jest.requireActual('react').useState(() => ++mockMounts);
      return <MockView testID="edit" mount={mount} {...props} />;
    },
  };
});

import {ReflectionSheet} from '../ReflectionSheet';

const SWIPE = 0;
const BACK_PRESS = 1;
const TOUCH_BACKDROP = 2;

const reflection = {
  id: 'post-1',
  body: 'A reflection',
  author: {name: 'Author', handle: 'author', verified: false},
};

function sheetFor(payload: object) {
  return (
    <ReflectionSheet
      {...({
        sheetId: 'reflection',
        payload,
      } as unknown as SheetProps<'reflection'>)}
    />
  );
}

async function render(payload: object = {reflection, mode: 'comments'}) {
  let tree!: TestRenderer.ReactTestRenderer;
  await act(async () => {
    tree = TestRenderer.create(sheetFor(payload));
  });
  const sheet = tree.root.findByProps({testID: 'sheet'});
  const request = (type: number): boolean => sheet.props.onRequestClose(type);
  const comments = () => tree.root.findByProps({testID: 'comments'});
  return {tree, request, comments};
}

describe('ReflectionSheet', () => {
  let alert: jest.SpyInstance;
  beforeEach(() => {
    mockReportBack = false;
    mockHideSheet.mockClear();
    alert = jest.spyOn(Alert, 'alert').mockImplementation(() => undefined);
  });
  afterEach(() => alert.mockRestore());

  it('closes at once without a draft', async () => {
    const {request} = await render();
    expect(request(SWIPE)).toBe(true);
    expect(request(TOUCH_BACKDROP)).toBe(true);
    expect(request(BACK_PRESS)).toBe(true);
    expect(alert).not.toHaveBeenCalled();
  });

  it('asks before a swipe, a backdrop tap or back throws a draft away', async () => {
    const {request, comments} = await render();
    await act(async () => {
      comments().props.onDirtyChange(true);
    });
    expect(request(SWIPE)).toBe(false);
    expect(request(TOUCH_BACKDROP)).toBe(false);
    expect(request(BACK_PRESS)).toBe(false);
    expect(alert).toHaveBeenCalledTimes(3);
    const buttons = alert.mock.calls[0][2];
    await act(async () => {
      buttons[1].onPress();
    });
    expect(mockHideSheet).toHaveBeenCalledWith('reflection');
  });

  it("edits the reader's own reflection, asking before changes are lost", async () => {
    const own = {id: '41234', body: 'Mine'};
    const onSaved = jest.fn();
    const {tree, request} = await render({
      reflection: own,
      mode: 'edit',
      onSaved,
    });
    const form = tree.root.findByProps({testID: 'edit'});
    expect(form.props).toMatchObject({
      reflection: own,
      surface: 'reflections_mine',
      onSaved,
    });
    expect(request(BACK_PRESS)).toBe(true);
    await act(async () => form.props.onDirtyChange(true));
    expect(request(SWIPE)).toBe(false);
    expect(alert).toHaveBeenCalledTimes(1);
    // Saved: the form closes the sheet itself.
    await act(async () => form.props.onDone());
    expect(mockHideSheet).toHaveBeenCalledWith('reflection');
  });

  it.each(['comments', 'report', 'edit'])(
    'starts the %s over for another post, not for the same one',
    async mode => {
      const {tree} = await render();
      const show = async (post: typeof reflection) => {
        await act(async () => tree.update(sheetFor({reflection: post, mode})));
        return tree.root.findByProps({testID: mode}).props;
      };
      const first = await show(reflection);
      const same = await show({...reflection, body: 'Edited'});
      expect(same.mount).toBe(first.mount);
      const other = await show({...reflection, id: 'post-2'});
      expect(other.postId ?? other.reflection.id).toBe('post-2');
      expect(other.mount).not.toBe(first.mount);
    },
  );

  it("lets a comment's report form take back first", async () => {
    const {request} = await render();
    mockReportBack = true;
    expect(request(BACK_PRESS)).toBe(false);
    expect(alert).not.toHaveBeenCalled();
    // A swipe is not a step back: with no draft, it closes.
    expect(request(SWIPE)).toBe(true);
  });
});
