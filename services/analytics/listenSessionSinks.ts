import type {ListenSessionEvents} from './ListenSession';
import {qfAnalytics} from './qf';

function notifyListening(
  send: (listener: typeof qfAnalytics.listening) => void,
): void {
  try {
    send(qfAnalytics.listening);
  } catch (error) {
    if (__DEV__) console.warn('[QfAnalytics] Listening failed', error);
  }
}

const quranFoundation: ListenSessionEvents = {
  started: props => notifyListening(listener => listener.started(props)),
  paused: props => notifyListening(listener => listener.paused(props)),
  resumed: props => notifyListening(listener => listener.resumed(props)),
  completed: props => notifyListening(listener => listener.completed(props)),
  skipped: props => notifyListening(listener => listener.skipped(props)),
  listeningChanged: change =>
    notifyListening(listener => {
      if (change.playing) listener.segmentOpened(change.track);
      else listener.segmentClosed();
    }),
  rateChanged: props =>
    notifyListening(listener => listener.rateChanged(props.new_rate)),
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
