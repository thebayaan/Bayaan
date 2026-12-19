import type {ListenSessionEvents} from './ListenSession';
import {qfAnalytics} from './qf';
import {guarded} from './qf/guarded';

const quranFoundation: ListenSessionEvents = {
  started: props => guarded(qfAnalytics.listening.started, props),
  paused: props => guarded(qfAnalytics.listening.paused, props),
  resumed: props => guarded(qfAnalytics.listening.resumed, props),
  completed: props => guarded(qfAnalytics.listening.completed, props),
  skipped: props => guarded(qfAnalytics.listening.skipped, props),
  listeningChanged(change) {
    if (change.playing)
      guarded(qfAnalytics.listening.segmentOpened, change.track);
    else guarded(qfAnalytics.listening.segmentClosed);
  },
};

export function createListenSessionEvents(
  postHog: ListenSessionEvents,
): ListenSessionEvents {
  const sinks = [postHog, quranFoundation];
  return {
    started: props => sinks.forEach(sink => sink.started(props)),
    paused: props => sinks.forEach(sink => sink.paused(props)),
    resumed: props => sinks.forEach(sink => sink.resumed(props)),
    completed: props => sinks.forEach(sink => sink.completed(props)),
    skipped: props => sinks.forEach(sink => sink.skipped(props)),
    // @ai-start
    progress: ms => guarded(qfAnalytics.listening.progress, ms),
    seeked: (from, to, at) =>
      guarded(qfAnalytics.listening.seeked, from, to, at),
    listeningChanged: change => {
      if (!change.track.ownUpload) postHog.listeningChanged(change);
      quranFoundation.listeningChanged(change);
    },
    // @ai-end
  };
}
