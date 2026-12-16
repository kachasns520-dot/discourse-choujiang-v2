import { setProperties } from "@ember/object";
import getURL from "discourse/lib/get-url";
import { resolveCurrentUser } from "./choujiang-current-user.js";

const POINTS_ENDPOINT = getURL("/choujiang/current-points.json");
const REFRESH_DELAYS_MS = [250, 1500];
const VISIBILITY_REFRESH_DELAYS_MS = [0, 1000];

let inFlightRefresh = null;
let currentUserSubscription = null;
let subscribedUserId = null;
let lifecycleBindingsInstalled = false;

function resolveMessageBus(api) {
  return (
    api.container.lookup?.("service:message-bus") ||
    api.container.lookup?.("service:messageBus") ||
    null
  );
}

function pointsChannelFor(userId) {
  return `/discourse-choujiang/points/${userId}`;
}

function dispatchPointsUpdated(payload) {
  if (typeof document === "undefined" || typeof CustomEvent === "undefined") {
    return;
  }

  document.dispatchEvent(
    new CustomEvent("discourse-choujiang:points-updated", {
      detail: payload,
    })
  );
}

function applyCurrentUserPoints(api, nextScore, payload = null) {
  if (!Number.isFinite(nextScore)) {
    return;
  }

  const currentUser = resolveCurrentUser(api);
  if (currentUser) {
    setProperties(currentUser, { gamification_score: nextScore });
  }

  dispatchPointsUpdated({
    ...(payload || {}),
    points: nextScore,
    gamification_score: nextScore,
  });
}

function handlePointsPayload(api, payload) {
  const nextScore = Number(
    payload?.gamification_score ?? payload?.points ?? Number.NaN
  );
  applyCurrentUserPoints(api, nextScore, payload);
  return payload;
}

export function subscribeCurrentUserPoints(api) {
  const currentUser = resolveCurrentUser(api);
  const userId = Number(currentUser?.id ?? currentUser?.user_id ?? Number.NaN);

  if (!Number.isFinite(userId) || userId <= 0) {
    return null;
  }

  if (subscribedUserId === userId && currentUserSubscription) {
    return currentUserSubscription;
  }

  if (currentUserSubscription) {
    currentUserSubscription.messageBus?.unsubscribe?.(
      currentUserSubscription.channel,
      currentUserSubscription.callback
    );
    currentUserSubscription = null;
    subscribedUserId = null;
  }

  const messageBus = resolveMessageBus(api);
  if (!messageBus?.subscribe) {
    return null;
  }

  const channel = pointsChannelFor(userId);
  const callback = (payload) => handlePointsPayload(api, payload);

  messageBus.subscribe(channel, callback);

  currentUserSubscription = {
    channel,
    callback,
    messageBus,
  };
  subscribedUserId = userId;

  return currentUserSubscription;
}

export async function refreshCurrentUserPoints(api) {
  const currentUser = resolveCurrentUser(api);
  if (!currentUser?.username) {
    return null;
  }

  if (inFlightRefresh) {
    return inFlightRefresh;
  }

  inFlightRefresh = fetch(POINTS_ENDPOINT, {
    method: "GET",
    credentials: "same-origin",
    headers: {
      Accept: "application/json",
    },
  })
    .then(async (response) => {
      if (!response.ok) {
        throw new Error(`Failed to refresh lottery points: ${response.status}`);
      }

      return response.json();
    })
    .then((payload) => handlePointsPayload(api, payload))
    .catch((error) => {
      // Keep this silent in production UI; failing to refresh points should not break posting.
      // eslint-disable-next-line no-console
      console.warn("[discourse-choujiang] unable to refresh current user points", error);
      return null;
    })
    .finally(() => {
      inFlightRefresh = null;
    });

  return inFlightRefresh;
}

export function scheduleCurrentUserPointsRefresh(api, delays = REFRESH_DELAYS_MS) {
  delays.forEach((delay) => {
    window.setTimeout(() => refreshCurrentUserPoints(api), delay);
  });
}

export function installCurrentUserPointsSync(api) {
  subscribeCurrentUserPoints(api);

  if (lifecycleBindingsInstalled || typeof window === "undefined") {
    return;
  }

  const refreshWhenVisible = () =>
    scheduleCurrentUserPointsRefresh(api, VISIBILITY_REFRESH_DELAYS_MS);

  window.addEventListener("focus", refreshWhenVisible);
  window.addEventListener("online", refreshWhenVisible);
  document.addEventListener("visibilitychange", () => {
    if (document.visibilityState === "visible") {
      refreshWhenVisible();
    }
  });

  lifecycleBindingsInstalled = true;
}
