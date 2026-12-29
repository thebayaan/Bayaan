// @ai-generated
/**
 * QuranReflect action events: Tadabbur's names and property formats, and
 * nothing sent for an ID the relay would refuse.
 */
const mockTrack = jest.fn();
jest.mock('../index', () => ({qfAnalytics: {track: mockTrack}}));

import {
  qfReflectCommentCreated,
  qfReflectCommentsOpened,
  qfReflectCreated,
  qfReflectEditClicked,
  qfReflectLike,
  qfReflectUpdated,
} from '../qfReflectEvents';

beforeEach(() => mockTrack.mockClear());

describe('qfReflectEvents', () => {
  it('sends likes and unlikes with the post type and surface', () => {
    qfReflectLike(true, {id: '41234'}, 'quran_reader');
    qfReflectLike(false, {id: '41234', type: 'lesson'}, 'reflection_community');
    expect(mockTrack.mock.calls).toEqual([
      [
        'post_like_clicked',
        {
          reflection_id: '41234',
          post_type: 'reflection',
          surface: 'quran_reader',
        },
      ],
      [
        'post_unlike_clicked',
        {
          reflection_id: '41234',
          post_type: 'lesson',
          surface: 'reflection_community',
        },
      ],
    ]);
  });

  it('sends a comments opening with the post comment count', () => {
    qfReflectCommentsOpened({id: '41234', commentsCount: 4});
    expect(mockTrack).toHaveBeenCalledWith('reflection_replies_expanded', {
      reflection_id: '41234',
      reply_count: 4,
    });
  });

  it('sends a comment as never a reply', () => {
    qfReflectCommentCreated('9001', '41234');
    expect(mockTrack).toHaveBeenCalledWith('user_reflection_comment_created', {
      comment_id: '9001',
      reflection_id: '41234',
      is_reply: false,
    });
  });

  it("sends a new reflection with Tadabbur's one-verse range and its length", () => {
    qfReflectCreated(
      '41235',
      '2:255',
      'Allāhu lā ilāha',
      'reflection_community',
    );
    expect(mockTrack).toHaveBeenCalledWith('user_reflection_created', {
      reflection_id: '41235',
      visibility: 'public',
      origin: 'composer',
      ranges: '2:255',
      length_chars: 15,
      surface: 'reflection_community',
    });
  });

  it('sends a comment or reflection once, however often its send is replayed', () => {
    qfReflectCommentCreated('901', '10023');
    qfReflectCommentCreated('901', '10023');
    qfReflectCreated('901', '2:255', 'Long enough', 'reflection_community');
    qfReflectCreated('901', '2:255', 'Long enough', 'reflection_community');
    expect(mockTrack).toHaveBeenCalledTimes(2);
  });

  it('sends a press on Edit, and the saved edit with its ranges', () => {
    qfReflectEditClicked('41234', 'reflections_mine');
    qfReflectUpdated(
      {
        id: '41234',
        visibility: 'public',
        ranges: [
          {surah: 2, from: 255, to: 257},
          {surah: 112, from: 1, to: 1},
        ],
      },
      'reflections_mine',
    );
    expect(mockTrack.mock.calls).toEqual([
      [
        'user_reflection_edit_clicked',
        {
          reflection_id: '41234',
          origin: 'composer',
          surface: 'reflections_mine',
        },
      ],
      [
        'user_reflection_updated',
        {
          reflection_id: '41234',
          visibility: 'public',
          ranges: '2:255-2:257,112:1',
          surface: 'reflections_mine',
        },
      ],
    ]);
  });

  it("sends a group's reflection as private, and leaves out ranges the relay would refuse", () => {
    const range = {surah: 1, from: 1, to: 1};
    for (const ranges of [[], Array.from({length: 21}, () => range)]) {
      qfReflectUpdated(
        {id: '41234', visibility: 'members', ranges},
        'reflections_mine',
      );
      expect(mockTrack).toHaveBeenLastCalledWith('user_reflection_updated', {
        reflection_id: '41234',
        visibility: 'private',
        surface: 'reflections_mine',
      });
    }
  });

  it('sends nothing for an ID that is not a QuranReflect number', () => {
    qfReflectLike(true, {id: 'abc'}, 'quran_reader');
    qfReflectCommentsOpened({id: '0', commentsCount: 1});
    qfReflectCommentCreated('', '41234');
    qfReflectCreated('12a', '2:255', 'text', 'reflection_community');
    qfReflectEditClicked('12a', 'reflections_mine');
    qfReflectUpdated(
      {id: '', visibility: 'public', ranges: []},
      'reflections_mine',
    );
    expect(mockTrack).not.toHaveBeenCalled();
  });
});
