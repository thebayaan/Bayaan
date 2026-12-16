import type {ListenSessionEvents} from './ListenSession';
import {qfAnalytics} from './qf';

const quranFoundation: ListenSessionEvents = {
  started: props => qfAnalytics.listening.started(props),
  paused: props => qfAnalytics.listening.paused(props),
  resumed: props => qfAnalytics.listening.resumed(props),
  completed: props => qfAnalytics.listening.completed(props),
  skipped: props => qfAnalytics.listening.skipped(props),
  listeningChanged(change) {
    if (change.playing) qfAnalytics.listening.segmentOpened(change.track);
    else qfAnalytics.listening.segmentClosed();
  },
  rateChanged: props => qfAnalytics.listening.rateChanged(props.new_rate),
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
    listeningChanged: change =>
      sinks.forEach(sink => sink.listeningChanged(change)),
    rateChanged: props => sinks.forEach(sink => sink.rateChanged(props)),
  };
}
