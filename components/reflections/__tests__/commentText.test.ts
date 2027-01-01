// @ai-generated
import {commentText} from '../commentText';

const shown = (body: string, formatted?: boolean) =>
  commentText({body, formatted});

describe('commentText', () => {
  it('shows the line breaks and characters of a formatted comment', () => {
    expect(
      shown('Salam<br>Me &amp; you<br />\nIt&#039;s &quot;fine&quot;', true),
    ).toBe('Salam\nMe & you\nIt\'s "fine"');
    expect(shown('<p>One</p><p>Two</p>', true)).toBe('One\nTwo');
    expect(
      shown('<font style="vertical-align: inherit;">جزاك الله</font>', true),
    ).toBe('جزاك الله');
  });

  it('decodes once, so typed code stays readable', () => {
    expect(shown('Use &amp;lt;br&amp;gt; and &lt;b&gt;', true)).toBe(
      'Use &lt;br&gt; and <b>',
    );
    expect(shown('Dear <name> &amp; family', true)).toBe(
      'Dear <name> & family',
    );
  });

  it('leaves every other comment as it was typed', () => {
    expect(shown('1 < 2 & <3', false)).toBe('1 < 2 & <3');
    // An older backend does not say.
    expect(shown('a<br>b')).toBe('a<br>b');
  });
});
