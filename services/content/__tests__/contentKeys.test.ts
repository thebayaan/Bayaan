import {idFromKey, isContentKind, keyFor, kindForKey} from '../contentKeys';

describe('content keys', () => {
  it('reads the kind from the key prefix', () => {
    expect(kindForKey('qf:tafsirs:169')).toBe('tafsir');
    expect(kindForKey('qf:translations:20')).toBe('translation');
    expect(kindForKey('qf:related_verses:1')).toBe('related_verses'); // @ai
    expect(kindForKey('qf:mutashabihat:1')).toBe('mutashabihat'); // @ai
    expect(kindForKey('qf:similar_wording:1')).toBe('similar_wording'); // @ai
    expect(kindForKey('qf:recitations:7')).toBeNull();
  });

  it('maps keys to bare QF ids and back', () => {
    expect(idFromKey('qf:tafsirs:169')).toBe('169');
    expect(idFromKey('qf:translations:20')).toBe('20');
    expect(keyFor('translation', '20')).toBe('qf:translations:20');
    expect(keyFor('tafsir', '169')).toBe('qf:tafsirs:169');
  });

  // @ai-start
  it('knows the word-by-word kinds', () => {
    expect(kindForKey('qf:word_by_word_translations:59')).toBe(
      'wbw_translation',
    );
    expect(kindForKey('qf:word_by_word_transliterations:60')).toBe(
      'wbw_transliteration',
    );
    expect(idFromKey('qf:word_by_word_translations:104')).toBe('104');
    expect(keyFor('wbw_translation', '59')).toBe(
      'qf:word_by_word_translations:59',
    );
    expect(isContentKind('wbw_transliteration')).toBe(true);
    expect(isContentKind('audio')).toBe(false);
  });
  // @ai-end
});
