// @ai-generated
import React from 'react';
import {Animated, ScrollView} from 'react-native';
import TestRenderer, {act} from 'react-test-renderer';
import {RewayatTabBar} from '../components/RewayatTabBar';

// While searching the profile, a tap on a tab must not only close the
// keyboard.
it('takes the first tap while the keyboard is up', () => {
  let renderer!: TestRenderer.ReactTestRenderer;
  act(() => {
    renderer = TestRenderer.create(
      <RewayatTabBar
        tabs={[{id: 'hafs', label: 'Hafs'}]}
        activeTabId="hafs"
        onTabChange={jest.fn()}
        theme={{colors: {text: '#000000', textSecondary: '#666666'}} as never}
        scrollX={new Animated.Value(0)}
        screenWidth={390}
      />,
    );
  });

  const bar = renderer.root.findByType(ScrollView as never);
  expect(bar.props.keyboardShouldPersistTaps).toBe('handled');
});
