import { siteSettingsObject } from "./choujiang-settings.js";

const ATTRIBUTE_RE = /([A-Za-z0-9_-]+)\s*=\s*"((?:\\.|[^"\\])*)"/g;
const FIRST_BLOCK_RE = /\[choujiang(?:\s+[^\]]*)?\][\s\S]*?\[\/choujiang\]/i;
const BLOCK_RE =
  /^\s*\[choujiang((?:\s+[^\s=]+\s*=\s*"[^"]*")*)\s*\]\s*([\s\S]*?)\s*\[\/choujiang\]\s*$/;

const DEFAULTS = {
  winners: 1,
  minimumPoints: 0,
  participationCost: 0,
  description: "",
  imageUrl: null,
};

function parseInteger(value, fallback = 0) {
  const parsed = Number.parseInt(String(value || "").trim(), 10);
  return Number.isNaN(parsed) ? fallback : parsed;
}

function stripBoundary(text) {
  return String(text || "");
}

function normalizeAttributeName(name) {
  return String(name || "").trim();
}

function parseAttributeValue(value) {
  return String(value || "")
    .replace(/\\"/g, '"')
    .replace(/\\\\/g, "\\");
}

function buildParams(rawParams = "") {
  const params = {};

  ATTRIBUTE_RE.lastIndex = 0;
  let match = ATTRIBUTE_RE.exec(rawParams);
  while (match !== null) {
    const key = normalizeAttributeName(match[1]);
    if (key) {
      params[key] = parseAttributeValue(match[2]);
    }
    match = ATTRIBUTE_RE.exec(rawParams);
  }

  return params;
}

function sanitizeTextField(value) {
  return String(value || "")
    .replace(/\[\/choujiang\]/gi, "[/ choujiang]")
    .replace(/\[choujiang\b/gi, "[ choujiang");
}

function sanitizeAttributeValue(value) {
  return String(value || "")
    .replace(/\[\/choujiang\]/gi, "[/ choujiang]")
    .replace(/\[choujiang\b/gi, "[ choujiang")
    .replace(/["\\]/g, (match) => `\\${match}`)
    .replace(/\r?\n/g, " ");
}

export function parseChoujiangBlock(raw) {
  const text = String(raw || "");
  const match = text.match(BLOCK_RE);
  if (!match) {
    return null;
  }

  const attrs = buildParams(match[1] || "");
  const description = stripBoundary(match[2] || "").trim();

  return {
    name: attrs.name || "",
    prize: attrs.prize || "",
    winners: parseInteger(attrs.winners, DEFAULTS.winners),
    startTime: attrs.startTime || "",
    drawTime: attrs.drawTime || "",
    timeZone: attrs.timeZone || "",
    minimumPoints: parseInteger(attrs.minimumPoints, DEFAULTS.minimumPoints),
    participationCost: parseInteger(
      attrs.participationCost,
      DEFAULTS.participationCost,
    ),
    description,
    imageUrl: attrs.imageUrl || null,
  };
}

export function normalizeLotteryData(
  data = {},
  siteSettings = siteSettingsObject(),
  currentUser = null,
) {
  const siteTimezone =
    siteSettings.choujiang_timezone || siteSettings.choujiang_time_zone;
  const userTimezone = currentUser?.user_option?.timezone;
  const parsedImage = data.imageUrl;

  const configuredMaxWinners = parseInteger(
    siteSettings.choujiang_max_winners,
    Infinity,
  );
  const maxWinners = configuredMaxWinners > 0 ? configuredMaxWinners : Infinity;

  return {
    name: String(data.name || "").trim(),
    prize: String(data.prize || "").trim(),
    winners: clampMinimum(parseInteger(data.winners, DEFAULTS.winners), {
      minimum: 1,
      maximum: maxWinners,
    }),
    drawTime: String(data.drawTime || "").trim(),
    startTime: String(data.startTime || "").trim(),
    timeZone: String(
      data.timeZone || siteTimezone || userTimezone || "Asia/Shanghai",
    ).trim(),
    minimumPoints: clampMinimum(Number.parseInt(data.minimumPoints, 10), {
      minimum: 0,
      maximum: parseInteger(
        siteSettings.choujiang_max_minimum_points,
        Infinity,
      ),
    }),
    participationCost: clampMinimum(
      Number.parseInt(data.participationCost, 10),
      {
        minimum: 0,
        maximum: parseInteger(
          siteSettings.choujiang_max_participation_cost,
          Infinity,
        ),
      },
    ),
    description: String(data.description || DEFAULTS.description).trim(),
    imageUrl:
      typeof parsedImage === "string" && parsedImage.trim()
        ? parsedImage.trim()
        : null,
  };
}

function clampMinimum(value, { minimum, maximum }) {
  const base = Number.isFinite(value) ? value : minimum;
  const max = Number.isFinite(maximum) ? maximum : Infinity;
  return Math.min(Math.max(base, minimum), max);
}

export function serializeChoujiangBlock(data) {
  const normalized = normalizeLotteryData(data || {});
  const winners = parseInt(normalized.winners, 10);
  const minPoints = normalized.minimumPoints;
  const cost = normalized.participationCost;
  const parts = {
    name: sanitizeAttributeValue(normalized.name),
    prize: sanitizeAttributeValue(normalized.prize),
    winners: Number.isFinite(winners) ? String(Math.max(1, winners)) : "1",
    startTime: sanitizeAttributeValue(normalized.startTime),
    drawTime: sanitizeAttributeValue(normalized.drawTime),
    timeZone: sanitizeAttributeValue(normalized.timeZone),
    minimumPoints: String(Math.max(0, parseInt(minPoints, 10) || 0)),
    participationCost: String(Math.max(0, parseInt(cost, 10) || 0)),
    imageUrl: normalizeImageUrl(normalized.imageUrl),
  };

  const attrs = `name="${parts.name}" prize="${parts.prize}" winners="${parts.winners}" startTime="${parts.startTime}" drawTime="${parts.drawTime}" timeZone="${parts.timeZone}" minimumPoints="${parts.minimumPoints}" participationCost="${parts.participationCost}" imageUrl="${parts.imageUrl}"`;
  const safeDescription = sanitizeTextField(normalized.description).trim();

  // bbcode 块必须和内容空一行才认开/闭标签，所以固定 "\n…\n"；
  // 但把说明两端空白去掉，避免每保存一次就多出空行。
  return `[choujiang ${attrs}]\n${safeDescription}\n[/choujiang]`;
}

export function replaceFirstChoujiangBlock(raw, replacement) {
  const text = String(raw || "");
  const nextBlock = String(replacement || "");
  const match = text.match(FIRST_BLOCK_RE);

  if (!match) {
    return text;
  }

  return `${text.slice(0, match.index)}${nextBlock}${text.slice(
    match.index + match[0].length,
  )}`;
}

function normalizeImageUrl(value) {
  if (!value) {
    return "";
  }

  // 偶尔会拿到字面量 "" 这种带引号的值，先剥一层再转义
  const cleaned = String(value).trim().replace(/^"+|"+$/g, "");
  return cleaned ? sanitizeAttributeValue(cleaned) : "";
}
