import { siteSetting } from "./choujiang-settings.js";

const DEFAULT_TIME_ZONE = "Asia/Shanghai";

export function getSiteTimeZone(explicitTimeZone = null) {
  const value = String(
    explicitTimeZone || siteSetting("choujiang_timezone") || DEFAULT_TIME_ZONE
  ).trim();

  return value || DEFAULT_TIME_ZONE;
}

export function normalizeSiteTimeInput(value) {
  return String(value || "").trim().replace("T", " ");
}

function parseNaiveSiteTimeToMs(rawValue, timeZone) {
  const normalized = normalizeSiteTimeInput(rawValue);
  const match = normalized.match(
    /^(\d{4})[-/](\d{1,2})[-/](\d{1,2})(?:[ T](\d{1,2}):(\d{1,2})(?::(\d{1,2}))?)?$/
  );

  if (!match) {
    return "";
  }

  const year = Number.parseInt(match[1], 10);
  const month = Number.parseInt(match[2], 10);
  const day = Number.parseInt(match[3], 10);
  const hour = Number.parseInt(match[4] || "0", 10);
  const minute = Number.parseInt(match[5] || "0", 10);
  const second = Number.parseInt(match[6] || "0", 10);
  const utcGuess = Date.UTC(year, month - 1, day, hour, minute, second);

  let formatter;
  try {
    formatter = new Intl.DateTimeFormat("en-US", {
      timeZone,
      year: "numeric",
      month: "2-digit",
      day: "2-digit",
      hour: "2-digit",
      minute: "2-digit",
      second: "2-digit",
      hour12: false,
    });
  } catch {
    formatter = new Intl.DateTimeFormat("en-US", {
      timeZone: DEFAULT_TIME_ZONE,
      year: "numeric",
      month: "2-digit",
      day: "2-digit",
      hour: "2-digit",
      minute: "2-digit",
      second: "2-digit",
      hour12: false,
    });
  }

  const parts = {};
  formatter.formatToParts(new Date(utcGuess)).forEach((part) => {
    if (part.type !== "literal") {
      parts[part.type] = part.value;
    }
  });

  const zoneAsUtc = Date.UTC(
    Number.parseInt(parts.year, 10),
    Number.parseInt(parts.month, 10) - 1,
    Number.parseInt(parts.day, 10),
    Number.parseInt(parts.hour, 10),
    Number.parseInt(parts.minute, 10),
    Number.parseInt(parts.second, 10)
  );

  return utcGuess - (zoneAsUtc - utcGuess);
}

export function parseSiteTimeToMs(rawValue, explicitTimeZone = null) {
  const value = String(rawValue || "").trim();
  if (!value) {
    return "";
  }

  if (/^\d{11,13}$/.test(value)) {
    const parsedEpoch = Number.parseInt(value, 10);
    return Number.isFinite(parsedEpoch) ? parsedEpoch : "";
  }

  if (/\b(?:UTC|GMT|Z|[+-]\d{2}:?\d{2})$/i.test(value)) {
    const zonedValue = Date.parse(value);
    return Number.isNaN(zonedValue) ? "" : zonedValue;
  }

  const siteTimeZone = getSiteTimeZone(explicitTimeZone);
  const parsedSiteTime = parseNaiveSiteTimeToMs(value, siteTimeZone);
  if (parsedSiteTime !== "") {
    return parsedSiteTime;
  }
  return "";
}

export function formatSiteTimeLabel(
  rawValue,
  { timeZone = null, fallback = "", withSeconds = false } = {}
) {
  const parsedMs =
    typeof rawValue === "number"
      ? rawValue
      : parseSiteTimeToMs(rawValue, timeZone);

  if (!Number.isFinite(parsedMs)) {
    return fallback;
  }

  let formatter;
  try {
    formatter = new Intl.DateTimeFormat("sv-SE", {
      timeZone: getSiteTimeZone(timeZone),
      year: "numeric",
      month: "2-digit",
      day: "2-digit",
      hour: "2-digit",
      minute: "2-digit",
      ...(withSeconds ? { second: "2-digit" } : {}),
      hour12: false,
    });
  } catch {
    formatter = new Intl.DateTimeFormat("sv-SE", {
      timeZone: DEFAULT_TIME_ZONE,
      year: "numeric",
      month: "2-digit",
      day: "2-digit",
      hour: "2-digit",
      minute: "2-digit",
      ...(withSeconds ? { second: "2-digit" } : {}),
      hour12: false,
    });
  }

  return formatter.format(new Date(parsedMs));
}
