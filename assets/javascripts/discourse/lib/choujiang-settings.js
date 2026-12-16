// 抽奖插件读站点设置只走官方 `site-settings` 服务。
// 之前用 window.settings，这个全局在 Discourse 里根本不存在，
// 所有上限/时区都静默退回写死的兜底值。
const DEFAULTS = {
  choujiang_timezone: "Asia/Shanghai",
  choujiang_max_winners: 100,
  choujiang_max_participation_cost: 10000,
  choujiang_max_minimum_points: 1000000,
};

let cachedSettings = null;

export function cacheSiteSettings(source) {
  if (source) {
    cachedSettings = source;
  }

  return cachedSettings;
}

export function cacheSiteSettingsFromApi(api) {
  return cacheSiteSettings(
    api?.container?.lookup?.("service:site-settings") || null,
  );
}

export function siteSettingsObject() {
  return cachedSettings || {};
}

export function siteSetting(name) {
  const value = cachedSettings?.[name];

  if (value === undefined || value === null || value === "") {
    return DEFAULTS[name] ?? null;
  }

  return value;
}

export function siteSettingNumber(name) {
  const parsed = Number(siteSetting(name));
  const fallback = DEFAULTS[name];

  return Number.isFinite(parsed) ? parsed : fallback;
}
