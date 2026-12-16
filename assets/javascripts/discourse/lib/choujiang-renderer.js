import getURL from "discourse/lib/get-url";
import { applyLocalDates } from "discourse/lib/local-dates";
import { i18n } from "discourse-i18n";
import ChoujiangParticipantsModal from "../components/modal/choujiang-participants/index.gjs";
import confetti from "./canvas-confetti.js";
import { parseChoujiangBlock } from "./choujiang-block.js";
import { currentUsernameLower } from "./choujiang-current-user.js";
import {
  formatSiteTimeLabel,
  getSiteTimeZone,
  normalizeSiteTimeInput,
  parseSiteTimeToMs,
} from "./choujiang-time.js";

let resultRevealIdSeed = 0;
const confettiSeenMemory = new Set();
const confettiSeenPrefix = "choujiang-confetti-seen:";
const confettiPalette = ["#0088cc", "#28a745", "#e45735", "#facc15"];
const participantSubscriptions = new Map();

function escapeHtml(value) {
  return String(value ?? "")
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;")
    .replace(/'/g, "&#39;");
}

// 拼进 HTML 属性时用：比 escapeHtml 多拦一层反引号与等号，避免闭合属性
function escapeAttribute(value) {
  return escapeHtml(value).replace(/`/g, "&#96;");
}

function dataAttribute(element, name) {
  const kebabName = name.replace(
    /[A-Z]/g,
    (match) => `-${match.toLowerCase()}`,
  );

  return (
    element.getAttribute(`data-${name}`) ||
    element.getAttribute(`data-${name.toLowerCase()}`) ||
    element.getAttribute(`data-${kebabName}`) ||
    ""
  );
}

function htmlToPlainText(value) {
  const decoder = document.createElement("div");
  decoder.innerHTML = String(value || "").replace(/<br\s*\/?\s*>/gi, "\n");
  return decoder.textContent || "";
}

function fieldsFromModernLottery(lottery) {
  return {
    抽奖名称: lottery.name,
    活动奖品: lottery.prize,
    获奖人数: lottery.winners,
    开始时间: lottery.startTime,
    开奖时间: lottery.drawTime,
    时区: lottery.timeZone,
    最低积分: lottery.minimumPoints,
    参与成本: lottery.participationCost,
    活动图片: lottery.imageUrl,
    简单说明: lottery.description,
  };
}

function composerPreviewNodeHtml(lottery) {
  return `<div class="composer-choujiang-node"
    data-name="${escapeAttribute(lottery.name)}"
    data-prize="${escapeAttribute(lottery.prize)}"
    data-winners="${escapeAttribute(lottery.winners)}"
    data-draw-time="${escapeAttribute(lottery.drawTime)}"
    data-time-zone="${escapeAttribute(lottery.timeZone)}"
    data-minimum-points="${escapeAttribute(lottery.minimumPoints)}"
    data-participation-cost="${escapeAttribute(lottery.participationCost)}"
    data-image-url="${escapeAttribute(lottery.imageUrl || "")}"
    data-description="${escapeAttribute(lottery.description)}">${escapeHtml(
      lottery.description,
    )}</div>`;
}

// 卡片上没有说明时会显示一句占位文案，这是给读者看的，不是作者写的内容。
// 保存时如果把占位文案当成说明写回正文，帖子就会被塞进一行假的说明。
function descriptionPlaceholderText() {
  return t("js.choujiang.cards.legacy_default_description", "回复参与，祝你好运！");
}

function cleanDescription(value) {
  const text = String(value || "").trim();
  if (!text) {
    return "";
  }

  return text === descriptionPlaceholderText() ? "" : text;
}

function lotteryDataFromPreviewNode(node) {
  return {
    name: dataAttribute(node, "name"),
    prize: dataAttribute(node, "prize"),
    winners: dataAttribute(node, "winners"),
    startTime: dataAttribute(node, "startTime"),
    drawTime: dataAttribute(node, "drawTime"),
    timeZone: dataAttribute(node, "timeZone"),
    minimumPoints: dataAttribute(node, "minimumPoints"),
    participationCost: dataAttribute(node, "participationCost"),
    imageUrl: dataAttribute(node, "imageUrl") || null,
    description: cleanDescription(
      dataAttribute(node, "description") ||
        node.querySelector(".choujiang-preview__description")?.textContent ||
        node.querySelector(".event-description__text")?.textContent,
    ),
  };
}

function fieldsFromComposerNode(node) {
  return {
    抽奖名称: dataAttribute(node, "name"),
    活动奖品: dataAttribute(node, "prize"),
    获奖人数: dataAttribute(node, "winners"),
    开始时间: dataAttribute(node, "startTime"),
    开奖时间: dataAttribute(node, "drawTime"),
    时区: dataAttribute(node, "timeZone"),
    最低积分: dataAttribute(node, "minimumPoints"),
    参与成本: dataAttribute(node, "participationCost"),
    活动图片: dataAttribute(node, "imageUrl"),
    简单说明:
      dataAttribute(node, "description") ||
      (node.querySelector(".choujiang-card") ? "" : node.textContent?.trim()) || "",
  };
}

function normalizeCardImageUrl(value) {
  const url = String(value || "").trim();
  if (!url) {
    return null;
  }

  if (/^https?:\/\//i.test(url)) {
    return url;
  }

  if (url.startsWith("/")) {
    return getURL(url);
  }

  return null;
}

function cardImageHtml(fields, altText) {
  const imageUrl = normalizeCardImageUrl(
    fields.活动图片 || fields.产品图片 || fields.image || fields["image url"],
  );

  if (!imageUrl) {
    return "";
  }

  const safeUrl = escapeAttribute(imageUrl);

  // 图片放在卡片底部：整宽、按最大高度裁切，不套 events 的 16:9 容器
  return `<figure class="choujiang-card__figure">
            <a class="lightbox" href="${safeUrl}" rel="nofollow ugc noopener">
              <img class="choujiang-card__image" src="${safeUrl}" alt="${escapeHtml(
                altText,
              )}" loading="lazy">
            </a>
          </figure>`;
}

function t(key, fallback, options = {}) {
  const translated = i18n(key, options);
  return translated && translated !== key && !translated.startsWith("[")
    ? translated
    : fallback;
}

const PREVIEW_FIELD_LABELS = {
  name: ["js.choujiang.fields.name", "Lottery name"],
  prize: ["js.choujiang.fields.prize", "Prize"],
  startTime: ["js.choujiang.fields.start_time", "开始时间"],
  drawTime: ["js.choujiang.fields.time", "Draw time"],
  winners: ["js.choujiang.fields.winners", "Winners"],
  rules: ["js.choujiang.modal_sections.rules", "Rules"],
  description: ["js.choujiang.fields.description", "Description"],
};

function previewFieldLabel(fieldName) {
  const [key, fallback] =
    PREVIEW_FIELD_LABELS[fieldName] || PREVIEW_FIELD_LABELS.description;

  return t(key, fallback);
}

function previewFieldAttrs(fieldName, composerPreview) {
  if (!composerPreview) {
    return "";
  }

  const label = escapeHtml(
    t("js.choujiang.composer.preview_edit_field_label", "Edit %{field}", {
      field: previewFieldLabel(fieldName),
    }),
  );

  return ` data-choujiang-preview-field="${escapeHtml(fieldName)}" role="button" tabindex="0" aria-label="${label}"`;
}

function cardRowHtml(iconName, contentHtml, className = "", attributes = "") {
  const classes = ["choujiang-card__row", className].filter(Boolean).join(" ");

  return `<div class="${classes}"${attributes}>
            <span class="choujiang-card__row-icon">${iconHtml(iconName)}</span>
            <div class="choujiang-card__row-body">${contentHtml}</div>
          </div>`;
}

function buildDrawId(fields) {
  const value = [
    fields.抽奖名称 || "",
    fields.开奖时间 || "",
    fields.时区 ||
      fields.开奖时区 ||
      fields.timezone ||
      fields["time zone"] ||
      "",
    fields.活动奖品 || "",
    fields.获奖人数 || "",
  ]
    .join("|")
    .trim();

  return encodeURIComponent(value || "draw");
}

function hasSeenConfetti(drawId) {
  if (!drawId) {return false;}
  const key = `${confettiSeenPrefix}${drawId}`;

  if (confettiSeenMemory.has(key)) {
    return true;
  }

  try {
    return window.localStorage?.getItem(key) === "1";
  } catch {
    return false;
  }
}

function markSeenConfetti(drawId) {
  if (!drawId) {return;}
  const key = `${confettiSeenPrefix}${drawId}`;

  confettiSeenMemory.add(key);
  try {
    window.localStorage?.setItem(key, "1");
  } catch {
    return;
  }
}

function playFullscreenConfetti(drawId) {
  if (!drawId || hasSeenConfetti(drawId)) {return;}

  markSeenConfetti(drawId);
  const reducedMotion = window.matchMedia?.(
    "(prefers-reduced-motion: reduce)",
  )?.matches;

  const makeFirework = (x, y, count = 70) => {
    confetti({
      particleCount: reducedMotion ? Math.ceil(count / 4) : count,
      spread: 360,
      startVelocity: 35,
      origin: { x, y },
      colors: confettiPalette,
      zIndex: 10000,
    });
  };

  const ensurePopper = (side) => {
    const className = `choujiang-confetti-popper choujiang-confetti-popper--${side}`;
    let popper = document.querySelector(`.${className.replaceAll(" ", ".")}`);
    if (!popper) {
      popper = document.createElement("div");
      popper.className = className;
      popper.setAttribute("aria-hidden", "true");
      popper.textContent = "🎉";
      document.body.appendChild(popper);
    }
    return popper;
  };

  const leftPopper = ensurePopper("left");
  const rightPopper = ensurePopper("right");

  window.setTimeout(() => makeFirework(0.2, 0.3, 60), 0);
  window.setTimeout(() => makeFirework(0.8, 0.3, 60), 500);
  window.setTimeout(() => makeFirework(0.35, 0.5, 40), 1000);
  window.setTimeout(() => makeFirework(0.65, 0.5, 40), 1150);
  window.setTimeout(() => makeFirework(0.5, 0.4, 60), 1300);
  window.setTimeout(() => makeFirework(0.25, 0.2, 90), 1500);
  window.setTimeout(() => makeFirework(0.75, 0.2, 90), 1600);
  window.setTimeout(() => makeFirework(0.5, 0.15, 150), 1750);

  window.setTimeout(() => {
    leftPopper.classList.add("is-visible");
    rightPopper.classList.add("is-visible");

    window.setTimeout(() => {
      confetti({
        particleCount: reducedMotion ? 25 : 100,
        angle: 60,
        spread: 70,
        startVelocity: 75,
        origin: { x: 0.1, y: 1 },
        colors: confettiPalette,
        zIndex: 10000,
      });

      confetti({
        particleCount: reducedMotion ? 25 : 100,
        angle: 120,
        spread: 70,
        startVelocity: 75,
        origin: { x: 0.9, y: 1 },
        colors: confettiPalette,
        zIndex: 10000,
      });

      window.setTimeout(() => {
        leftPopper.classList.remove("is-visible");
        rightPopper.classList.remove("is-visible");
      }, 1500);
    }, 300);
  }, 2100);
}

function iconHtml(name) {
  const safeName = escapeHtml(name);
  return `<svg class="fa d-icon d-icon-${safeName} svg-icon svg-string" aria-hidden="true"><use href="#${safeName}"></use></svg>`;
}

function parseFields(rawBlock) {
  const content = rawBlock
    .replace(/<br\s*\/?\s*>/gi, "\n")
    .replace(/<\/?[^>]+>/g, "");
  const lines = content
    .split("\n")
    .map((l) => l.trim())
    .filter((l) => l);

  const fields = {};
  lines.forEach((line) => {
    const m = line.match(/^([^：:]+)[：:](.*)$/);
    if (m) {fields[m[1].trim()] = m[2].trim();}
  });
  return fields;
}

function formatDrawTime(fields, fallbackKey, fallbackText) {
  const rawDrawTime = String(fields.开奖时间 || "").trim();
  const timeZone = String(
    fields.时区 ||
      fields.开奖时区 ||
      fields.timezone ||
      fields["time zone"] ||
      "",
  ).trim();
  return formatSiteTimeLabel(rawDrawTime, {
    fallback: rawDrawTime || t(fallbackKey, fallbackText),
    timeZone,
  });
}

function buildDrawTimeHtml(fields, fallbackKey, fallbackText) {
  const rawDrawTime = String(fields.开奖时间 || "").trim();
  const fallback = escapeHtml(
    formatDrawTime(fields, fallbackKey, fallbackText),
  );
  const normalized = normalizeSiteTimeInput(rawDrawTime);
  const match = normalized.match(
    /^(\d{4})[-/](\d{1,2})[-/](\d{1,2})(?:[ T](\d{1,2}):(\d{1,2})(?::(\d{1,2}))?)?$/,
  );

  if (!match) {
    return fallback;
  }

  const date = [
    match[1],
    match[2].padStart(2, "0"),
    match[3].padStart(2, "0"),
  ].join("-");
  const time = [match[4] || "00", match[5] || "00", match[6] || "00"]
    .map((part) => part.padStart(2, "0"))
    .join(":");
  const timezone = escapeHtml(
    getSiteTimeZone(
      fields.时区 || fields.开奖时区 || fields.timezone || fields["time zone"],
    ),
  );

  return `<span class="discourse-local-date" data-date="${date}" data-time="${time}" data-timezone="${timezone}" data-format="LLL" data-calendar="on">${fallback}</span>`;
}

function applyNativeLocalDates(element, api = null) {
  const dates = Array.from(element.querySelectorAll(".discourse-local-date"));
  if (!dates.length) {
    return;
  }

  const siteSettings = api?.container?.lookup?.("service:site-settings");
  if (!siteSettings) {
    return;
  }

  const timezone = api?.getCurrentUser?.()?.user_option?.timezone;
  applyLocalDates(dates, siteSettings, timezone);
}

function drawDateParts(fields) {
  const rawDrawTime = String(fields.开奖时间 || "").trim();
  const match = rawDrawTime.match(/^(\d{4})-(\d{2})-(\d{2})/);
  if (!match) {
    return { month: "--", day: "--" };
  }

  return {
    month: `${Number(match[2])}月`,
    day: String(Number(match[3])),
  };
}

function resolveCountText(value, fallback) {
  const raw = String(value || "").trim();
  if (!raw) {return String(fallback || "0");}
  return raw;
}

function participantSummaryHtml() {
  const label = escapeHtml(
    t("js.choujiang.cards.empty_participants_label", "暂无参与者，抢先参与"),
  );

  return `<div class="choujiang-card__row choujiang-card__row--people" data-choujiang-participants>
            <span class="choujiang-card__row-icon">
              <button class="choujiang-card__people-btn choujiang-card__participants-trigger" type="button" title="${label}" aria-label="${label}" aria-haspopup="dialog">
                ${iconHtml("users")}
                <span class="choujiang-card__participants-badge" hidden>0</span>
              </button>
            </span>
            <div class="choujiang-card__row-body choujiang-card__people-body">
              <ul class="choujiang-card__avatars choujiang-card__participant-avatars"></ul>
              <span class="choujiang-card__participants-count"></span>
            </div>
          </div>`;
}

function resolveTopicId() {
  const match = window.location.pathname.match(/\/t\/(?:[^/]+\/)?(\d+)/);
  return match ? Number.parseInt(match[1], 10) : null;
}

function participantAvatarUrl(template, size = 45) {
  const value = String(template || "");
  if (!value) {
    return "";
  }
  return getURL(value.replace("{size}", String(size)));
}

function participantItemHtml(participant, mode = "avatar") {
  const username = escapeHtml(participant.username);
  const name = escapeHtml(participant.name || participant.username);
  const avatarUrl = escapeHtml(
    participantAvatarUrl(participant.avatar_template),
  );
  const winnerClass = participant.winner_rank ? " is-winner" : "";
  const winnerLabel = participant.winner_rank
    ? ` #${participant.winner_rank}`
    : "";
  const flairIcon = participant.winner_rank ? "award" : "check";
  const statusLabel = escapeHtml(
    t("js.choujiang.cards.participant_status_label", "Joined"),
  );

  if (mode === "list") {
    return `<li class="choujiang-card__participant-list-item${winnerClass}"><a class="choujiang-card__participant-user" data-user-card="${username}" title="${username}${winnerLabel}"><img class="avatar" src="${avatarUrl}" width="24" height="24" alt="${username}"><span class="username">${name}</span><span class="avatar-flair" title="${statusLabel}">${iconHtml(flairIcon)}</span></a></li>`;
  }

  return `<li class="choujiang-card__avatar-item${winnerClass}"><a class="choujiang-card__avatar-link" title="${username}${winnerLabel}" data-user-card="${username}"><img class="avatar" src="${avatarUrl}" width="24" height="24" alt="${username}"></a></li>`;
}

function preloadedParticipants(api) {
  const topic = api?.container?.lookup?.("controller:topic")?.model;
  const count = topic?.choujiang_participants_count;

  if (typeof count !== "number") {
    return null;
  }

  return {
    participants_count: count,
    participants: Array.isArray(topic.choujiang_sample_participants)
      ? topic.choujiang_sample_participants
      : [],
  };
}

function fetchParticipants(topicId, all = false) {
  const suffix = all ? "&all=true" : "";
  return fetch(
    getURL(`/choujiang/participants.json?topic_id=${topicId}${suffix}`),
    {
      credentials: "same-origin",
      headers: { Accept: "application/json" },
    },
  );
}

function participantChannel(topicId) {
  return `/discourse-choujiang/participants/${topicId}`;
}

function resolveMessageBus(api) {
  return (
    api?.container?.lookup?.("service:message-bus") ||
    api?.container?.lookup?.("service:messageBus") ||
    null
  );
}

function renderParticipantSummary(container, payload, api = null) {
  const count = Number(payload?.participants_count || 0);
  const triggerEl = container.querySelector(
    ".choujiang-card__participants-trigger",
  );
  const badgeEl = container.querySelector(
    ".choujiang-card__participants-badge",
  );
  const avatarsEl = container.querySelector(
    ".choujiang-card__participant-avatars",
  );
  const countEl = container.querySelector(
    ".choujiang-card__participants-count",
  );
  if (!triggerEl || !badgeEl || !avatarsEl) {
    return;
  }

  const label =
    count > 0
      ? `${count} ${t("js.choujiang.cards.participants_label", "人已参与")}`
      : t("js.choujiang.cards.empty_participants_label", "暂无参与者，抢先参与");
  triggerEl.setAttribute("title", label);
  triggerEl.setAttribute("aria-label", label);
  badgeEl.textContent = String(count);
  badgeEl.hidden = count === 0;
  avatarsEl.innerHTML = "";

  if (countEl) {
    countEl.textContent = label;
    countEl.classList.toggle("is-empty", count === 0);
  }

  const participants = payload?.participants || [];


  // events 那种紧凑展示：只铺几个头像，剩下的折成 +N


  const MAX_AVATAR_COUNT = 6;


  participants.slice(0, MAX_AVATAR_COUNT).forEach((participant) => {


    avatarsEl.insertAdjacentHTML("beforeend", participantItemHtml(participant));


  });



  const remaining = Math.max(count - Math.min(participants.length, MAX_AVATAR_COUNT), 0);


  if (remaining > 0) {


    avatarsEl.insertAdjacentHTML(


      "beforeend",


      `<li class="choujiang-card__avatar-item choujiang-card__avatar-more"><span class="choujiang-card__avatar-more-label">+${remaining}</span></li>`,


    );


  }

  const card = container.closest(".choujiang-card");
  if (!card || card.classList.contains("choujiang-card--preview")) {
    return;
  }

  const me = currentUsernameLower(api);
  const joined = Boolean(
    me &&
      participants.some(
        (participant) =>
          String(participant?.username || "").toLowerCase() === me,
      ),
  );

  card.classList.toggle("is-joined", joined);

  const cta = card.querySelector(".choujiang-card__reply-cta");
  if (cta && joined) {
    cta.textContent = t("js.choujiang.cards.joined_badge", "已参与 · 等待开奖");
    cta.classList.add("is-joined");
  }

  // 已参与的人要提前知道：删掉自己的回复就等于退出抽奖
  const hint = container.querySelector(".choujiang-card__quit-hint");
  if (joined && !hint) {
    container.insertAdjacentHTML(
      "beforeend",
      '<span class="choujiang-card__quit-hint">删除自己的回复会退出抽奖</span>',
    );
  } else if (!joined && hint) {
    hint.remove();
  }
}

function openParticipantModal(api, topicId, container) {
  const modal = api?.container?.lookup?.("service:modal");
  if (!modal?.show) {
    return;
  }

  const count = Number(
    container.querySelector(".choujiang-card__participants-badge")
      ?.textContent || 0,
  );
  modal.show(ChoujiangParticipantsModal, {
    model: {
      topicId,
      count,
      onRefresh: (payload) => renderParticipantSummary(container, payload, api),
    },
  });
}

async function refreshParticipantSummaries(topicId, containers = null, api = null) {
  const targetContainers = containers
    ? Array.from(containers)
    : Array.from(document.querySelectorAll("[data-choujiang-participants]"));

  if (!targetContainers.length) {
    return;
  }

  const response = await fetchParticipants(topicId);
  if (!response.ok) {
    return;
  }

  const payload = await response.json();
  targetContainers.forEach((container) => {
    renderParticipantSummary(container, payload, api);
  });
}

function subscribeParticipantSummaries(api, topicId) {
  if (!topicId || participantSubscriptions.has(topicId)) {
    return;
  }

  const messageBus = resolveMessageBus(api);
  if (!messageBus?.subscribe) {
    return;
  }

  const channel = participantChannel(topicId);
  const callback = (payload) => {
    if (Number(payload?.topic_id) !== Number(topicId)) {
      return;
    }

    refreshParticipantSummaries(topicId, null, api).catch(() => {
      // Participant display is decorative; never break card rendering.
    });
  };

  messageBus.subscribe(channel, callback);
  participantSubscriptions.set(topicId, { channel, callback, messageBus });
}

function bindParticipantSummaries(element, api = null) {
  const topicId = resolveTopicId();
  if (!topicId) {
    return;
  }

  const containers = Array.from(
    element.querySelectorAll(
      ".choujiang-card:not(.choujiang-card--preview) [data-choujiang-participants]",
    ),
  );
  if (!containers.length) {
    return;
  }

  const refresh = async () => {
    try {
      await refreshParticipantSummaries(topicId, containers, api);
    } catch {
      // Participant display is decorative; never break card rendering.
    }
  };

  containers.forEach((container) => {
    const trigger = container.querySelector(
      ".choujiang-card__participants-trigger",
    );
    if (!trigger || trigger.dataset.bound === "1") {
      return;
    }

    trigger.dataset.bound = "1";
    trigger.setAttribute("aria-haspopup", "dialog");
    trigger.addEventListener("click", () => {
      openParticipantModal(api, topicId, container);
    });
  });

  // 人数和前几个头像已经跟着 topic 响应一起下发了，首屏不用再打接口
  const preloaded = preloadedParticipants(api);
  if (preloaded) {
    containers.forEach((container) =>
      renderParticipantSummary(container, preloaded, api),
    );
  } else {
    refresh();
  }

  subscribeParticipantSummaries(api, topicId);

}

function bindCreatorRows(element) {
  const bindCardCreator = (card) => {
    const creator = card.querySelector(".choujiang-card__creator");
    if (!creator || creator.dataset.bound === "1") {
      return;
    }

    const article = card.closest("article[data-user-id]");
    const post = article?.closest(".topic-post") || article;
    const avatarLink = post?.querySelector(".topic-avatar a[data-user-card]");
    const nameLink = post?.querySelector(
      ".topic-meta-data a[data-user-card], .names a[data-user-card]",
    );
    const username = nameLink?.dataset.userCard || avatarLink?.dataset.userCard;
    const separator = card.querySelector(".choujiang-card__creator-separator");
    if (!username) {
      if (separator) {
        separator.hidden = true;
      }

      const attempts = Number(creator.dataset.attempts || 0);
      if (attempts < 5) {
        creator.dataset.attempts = String(attempts + 1);
        window.setTimeout(() => bindCardCreator(card), 250);
      }
      return;
    }

    const avatar = avatarLink?.querySelector("img.avatar");
    const avatarSrc = escapeAttribute(avatar?.getAttribute("src") || "");
    const displayName = escapeHtml(nameLink?.textContent?.trim() || username);
    const safeUsername = escapeAttribute(username);
    const createdBy = escapeHtml(
      t("js.choujiang.cards.created_by", "created by"),
    );

    creator.innerHTML = `<span class="choujiang-card__created-by">${createdBy}</span><span class="choujiang-card__creator-link"><a class="choujiang-card__avatar-link" data-user-card="${safeUsername}">${avatarSrc ? `<img alt="" width="24" height="24" src="${avatarSrc}" class="avatar" title="${safeUsername}">` : ""}<span class="username">${displayName}</span></a></span>`;
    creator.hidden = false;
    if (separator) {
      separator.hidden = false;
    }
    creator.dataset.bound = "1";
  };

  element
    .querySelectorAll(".choujiang-card:not(.choujiang-card--preview)")
    .forEach(bindCardCreator);
}

function drawStateFor(fields) {
  const raw = String(fields.开奖时间 || "").trim();
  const timeZone = String(
    fields.时区 || fields.开奖时区 || fields.timezone || fields["time zone"] || "",
  ).trim();
  const parsed = parseSiteTimeToMs(raw, timeZone);

  if (!Number.isFinite(parsed)) {
    return { state: "open", label: "" };
  }

  const remaining = parsed - Date.now();
  if (remaining <= 0) {
    return { state: "due", label: "" };
  }

  const minutes = Math.max(1, Math.floor(remaining / 60000));
  const days = Math.floor(minutes / 1440);
  const hours = Math.floor((minutes % 1440) / 60);
  const label =
    days > 0
      ? `${days} 天 ${hours} 小时`
      : hours > 0
        ? `${hours} 小时 ${minutes % 60} 分`
        : `${minutes} 分钟`;

  return { state: remaining <= 60 * 60 * 1000 ? "soon" : "open", label };
}



function splitDescriptionMedia(rawText) {
  const images = [];
  const text = String(rawText || "").replace(
    /!\[([^\]]*)\]\(([^)\s]+)\)/g,
    (_match, alt, url) => {
      if (/^https?:\/\/|^\/uploads\//.test(url)) {
        images.push({ alt, url });
      }
      return "";
    },
  );

  return { text: text.replace(/\n{3,}/g, "\n\n").trim(), images };
}

function descriptionGalleryHtml(images) {
  if (!images.length) {
    return "";
  }

  const items = images
    .map(
      ({ alt, url }) =>
        "<div class=\"lightbox-wrapper\"><a class=\"lightbox\" href=\"" + escapeHtml(url) + "\"><img src=\"" + escapeHtml(url) + "\" alt=\"" + escapeHtml(alt || "") + "\" loading=\"lazy\"></a></div>",
    )
    .join("");

  return cardRowHtml(
    "images",
    "<div class=\"choujiang-card__gallery\">" + items + "</div>",
    "choujiang-card__row--gallery",
  );
}

function buildLegacyCardHtml(fields, options = {}) {
  const composerPreview = options.composerPreview === true;
  const name = escapeHtml(
    fields.抽奖名称 || t("js.choujiang.cards.default_title", "抽奖活动"),
  );
  const prize = escapeHtml(
    fields.活动奖品 || t("js.choujiang.cards.default_prize", "神秘奖品"),
  );
  const winners = escapeHtml(resolveCountText(fields.获奖人数, "1"));
  const drawTime = buildDrawTimeHtml(
    fields,
    "js.choujiang.cards.pending_draw_time",
    "待定",
  );
  const minPoints = escapeHtml(fields.最低积分 || "0");
  const entryCost = escapeHtml(fields.参与成本 || "0");
  const descriptionHtml = options.descriptionHtml || "";
  const media = splitDescriptionMedia(descriptionHtml ? "" : fields.简单说明 || "");
  const description = escapeHtml(
    media.text ||
      t("js.choujiang.cards.legacy_default_description", "回复参与，祝你好运！"),
  );
  const galleryHtml = descriptionGalleryHtml(media.images);
  const dateParts = drawDateParts(fields);
  const month = escapeHtml(dateParts.month);
  const day = escapeHtml(dateParts.day);
  const drawState = drawStateFor(fields);
  const autoJoinText = escapeHtml(
    drawState.state === "due"
      ? t("js.choujiang.cards.cta_closed", "抽奖已结束")
      : t("js.choujiang.cards.legacy_join_cta", "回复本帖即可参与。"),
  );
  const countdownHtml = drawState.label
    ? `<span class="choujiang-card__countdown">${escapeHtml(
        t("js.choujiang.cards.remaining_prefix", "还剩"),
      )} ${escapeHtml(drawState.label)}</span>`
    : "";
  const cardClass = `choujiang-card choujiang-card--${drawState.state}${
    composerPreview ? " choujiang-card--preview" : ""
  }`;
  const startRaw = String(fields.开始时间 || "").trim();
  const startTimeHtml = startRaw
    ? cardRowHtml(
        "clock",
        `<p class="choujiang-card__date-line choujiang-card__start-line">开始 ${buildDrawTimeHtml(
          { ...fields, 开奖时间: startRaw },
          "js.choujiang.cards.pending_draw_time",
          startRaw,
        )}</p>`,
        "choujiang-card__row--start",
        previewFieldAttrs("startTime", composerPreview),
      )
    : "";
  const creatorText = composerPreview
    ? escapeHtml(t("js.choujiang.composer.preview_created_by", "由你创建"))
    : "";
  const creatorHidden = composerPreview ? "" : " hidden";
  const creatorSeparatorHidden = composerPreview ? "" : " hidden";
  const participantsHtml = participantSummaryHtml();
  const entryActionHtml = composerPreview
    ? ""
    : `<div class="choujiang-card__actions">
         <span class="btn btn-default choujiang-card__reply-cta">${autoJoinText}</span>
       </div>`;
  const previewEditLabel = escapeHtml(
    t("js.choujiang.composer.preview_edit_label", "编辑预览抽奖"),
  );
  const previewEditButton = composerPreview
    ? `<button class="btn-flat choujiang-card__settings" type="button" title="${previewEditLabel}" aria-label="${previewEditLabel}">
         ${iconHtml("gear")}
       </button>`
    : "";

  return `
      <article class="${cardClass}">
        <div class="choujiang-card__widget">
          <header class="choujiang-card__header">
            <div class="choujiang-card__date">
              <span class="choujiang-card__month">${month}</span>
              <span class="choujiang-card__day">${day}</span>
            </div>
            <div class="choujiang-card__info">
              <span class="choujiang-card__name"${previewFieldAttrs("name", composerPreview)}>${name}</span>
              <div class="choujiang-card__meta">
                <span class="choujiang-card__status">${escapeHtml(
                  t("js.choujiang.cards.legacy_live_badge", "进行中"),
                )}</span>
                <span class="choujiang-card__creator-separator"${creatorSeparatorHidden}>·</span>
                <span class="choujiang-card__creator"${creatorHidden}>${creatorText}</span>
              </div>
            </div>
            ${previewEditButton}
          </header>

          ${startTimeHtml}
          ${cardRowHtml("clock", `<p class="choujiang-card__date-line">${drawTime}${countdownHtml}</p>`, "choujiang-card__row--date", previewFieldAttrs("drawTime", composerPreview))}
          ${cardRowHtml("award", `<p>${prize}</p>`, "choujiang-card__row--prize", previewFieldAttrs("prize", composerPreview))}
          ${cardRowHtml(
            "trophy",
            `<p>${escapeHtml(
              t("js.choujiang.cards.labels.winner_slots", "中奖名额"),
            )}: ${winners}</p>`,
            "choujiang-card__row--slots",
            previewFieldAttrs("winners", composerPreview),
          )}
          ${cardRowHtml(
            "award",
            `<p>${escapeHtml(
              t("js.choujiang.cards.labels.min_points", "最低积分"),
            )}: ${minPoints} · ${escapeHtml(
              t("js.choujiang.cards.labels.entry_cost", "参与成本"),
            )}: ${entryCost}</p>`,
            "choujiang-card__row--rules",
            previewFieldAttrs("rules", composerPreview),
          )}
          ${participantsHtml}
          ${cardRowHtml(
            "file-lines",
            descriptionHtml
              ? `<div class="choujiang-card__desc">${descriptionHtml}</div>`
              : `<p class="choujiang-card__desc">${description}</p>`,
            "choujiang-card__row--desc",
            descriptionHtml ? "" : previewFieldAttrs("description", composerPreview),
          )}
          ${galleryHtml}
          ${cardImageHtml(fields, prize)}
          ${entryActionHtml}
        </div>
      </article>
    `;
}

function buildLegacyResultCardHtml(fields, options = {}) {
  const composerPreview = options.composerPreview === true;
  const name = escapeHtml(
    fields.抽奖名称 || t("js.choujiang.cards.default_title", "抽奖活动"),
  );
  const prize = escapeHtml(
    fields.活动奖品 || t("js.choujiang.cards.default_prize", "神秘奖品"),
  );
  const winners = escapeHtml(resolveCountText(fields.获奖人数, "1"));
  const drawTime = buildDrawTimeHtml(
    fields,
    "js.choujiang.cards.drawn_state",
    "已开奖",
  );
  const resultText = escapeHtml(
    fields.结果文案 ||
      t("js.choujiang.cards.default_result_done", "本次抽奖已完成，恭喜中奖者！"),
  );
  const winnerItems = String(fields.中奖名单 || "")
    .split(/[、,，\s]+/)
    .map((item) => item.trim())
    .filter(Boolean);
  const winnerUsers = winnerItems
    .map((item) =>
      String(item || "")
        .trim()
        .replace(/^@+/, "")
        .toLowerCase(),
    )
    .filter(Boolean);
  const drawId = escapeHtml(buildDrawId(fields));
  const winnerUsersData = escapeHtml(winnerUsers.join(","));
  const winnerChips = winnerItems.length
    ? winnerItems
        .map((item) => String(item || "").trim().replace(/^@+/, ""))
        .filter(Boolean)
        .map((namePart) => {
          const safeLabel = escapeHtml(`@${namePart}`);
          const safeHref = `/u/${encodeURIComponent(namePart)}`;
          const safeAttr = escapeHtml(namePart);
          return `<a class="choujiang-card__winner winner-link mention" href="${safeHref}" data-user-card="${safeAttr}">${safeLabel}</a>`;
        })
        .join("")
    : "";
  const revealLabel = escapeHtml(
    t("js.choujiang.cards.legacy_reveal_winners", "查看中奖者"),
  );
  const hideLabel = escapeHtml(
    t("js.choujiang.cards.legacy_hide_winners", "收起中奖者"),
  );
  const encourageText = escapeHtml(
    t("js.choujiang.cards.legacy_encourage_tip", "感谢参与本次抽奖。"),
  );
  const dateParts = drawDateParts(fields);
  const month = escapeHtml(dateParts.month);
  const day = escapeHtml(dateParts.day);
  const cardClass = `choujiang-card choujiang-card--result${
    composerPreview ? " choujiang-card--preview" : ""
  }`;

  const revealArea = composerPreview
    ? ""
    : winnerItems.length
      ? `<div class="choujiang-card__result">
          <button class="choujiang-result-toggle choujiang-card__reveal" type="button" aria-expanded="false" data-show-label="${revealLabel}" data-hide-label="${hideLabel}">${revealLabel}</button>
          <div class="choujiang-card__winner-row" hidden>${winnerChips}</div>
          <p class="choujiang-card__encourage-tip" hidden>${encourageText}</p>
        </div>`
      : `<div class="choujiang-card__result choujiang-card__no-winner">
          <p>${escapeHtml(t("js.choujiang.cards.no_winner_title", "本轮无人中奖"))}</p>
        </div>`;

  return `
      <article class="${cardClass}" data-draw-id="${drawId}" data-winners="${winnerUsersData}">
        <div class="choujiang-card__widget">
          <header class="choujiang-card__header">
            <div class="choujiang-card__date">
              <span class="choujiang-card__month">${month}</span>
              <span class="choujiang-card__day">${day}</span>
            </div>
            <div class="choujiang-card__info">
              <span class="choujiang-card__name">${name}</span>
              <div class="choujiang-card__meta">
                <span class="choujiang-card__status choujiang-card__status--closed">${escapeHtml(
                  t("js.choujiang.cards.legacy_drawn_badge", "已开奖"),
                )}</span>
              </div>
            </div>
          </header>

          ${cardRowHtml("clock", `<p class="choujiang-card__date-line">${drawTime}</p>`, "choujiang-card__row--date")}
          ${cardRowHtml("award", `<p>${prize}</p>`, "choujiang-card__row--prize")}
          ${cardRowHtml(
            "trophy",
            `<p>${escapeHtml(
              t("js.choujiang.cards.labels.winner_slots", "中奖名额"),
            )}: ${winners}</p>`,
            "choujiang-card__row--slots",
          )}
          ${participantSummaryHtml()}
          ${cardRowHtml(
            "file-lines",
            `<p class="choujiang-card__desc">${resultText}</p>`,
            "choujiang-card__row--desc",
          )}
          ${cardImageHtml(fields, prize)}
          ${revealArea}
        </div>
      </article>
    `;
}

function bindLegacyResultInteractions(element, api = null) {
  element
    .querySelectorAll(
      ".choujiang-card:not(.choujiang-card--preview) .choujiang-result-toggle",
    )
    .forEach((button) => {
      if (button.dataset.bound === "1") {return;}

      const card = button.closest(".choujiang-card--result");
      const winnerRow = card?.querySelector(".choujiang-card__winner-row");
      if (winnerRow) {
        if (!winnerRow.id) {
          resultRevealIdSeed += 1;
          winnerRow.id = `choujiang-winner-row-${resultRevealIdSeed}`;
        }
        button.setAttribute("aria-controls", winnerRow.id);
      }

      button.dataset.bound = "1";
      button.addEventListener("click", () => {
        const resultCard = button.closest(".choujiang-card--result");
        const row = resultCard?.querySelector(".choujiang-card__winner-row");
        const encourageTip = resultCard?.querySelector(
          ".choujiang-card__encourage-tip",
        );
        if (!resultCard || !row) {return;}

        const expanded = button.getAttribute("aria-expanded") === "true";
        if (expanded) {
          button.setAttribute("aria-expanded", "false");
          button.textContent =
            button.dataset.showLabel ||
            t("js.choujiang.cards.legacy_reveal_winners", "Show winners");
          row.hidden = true;
          if (encourageTip) {encourageTip.hidden = true;}
          resultCard.classList.remove("is-revealed");
        } else {
          button.setAttribute("aria-expanded", "true");
          button.textContent =
            button.dataset.hideLabel ||
            t("js.choujiang.cards.legacy_hide_winners", "Hide winners");
          row.hidden = false;
          resultCard.classList.add("is-revealed");

          const currentUser = currentUsernameLower(api);
          const winnerUsers = (resultCard.dataset.winners || "")
            .split(",")
            .map((u) => u.trim().toLowerCase())
            .filter(Boolean);

          if (currentUser && winnerUsers.includes(currentUser)) {
            if (encourageTip) {encourageTip.hidden = true;}
            playFullscreenConfetti(resultCard.dataset.drawId || "");
          } else {
            if (encourageTip) {encourageTip.hidden = false;}
          }
        }
      });
    });
}

function previewInlineInputHtml(fieldName, lottery) {
  if (fieldName === "rules") {
    return `<label class="composer-choujiang-preview-inline-editor__field">
              <span>最低积分</span>
              <input class="composer-choujiang-preview-inline-editor__input" data-preview-inline-input="minimumPoints" type="number" min="0" value="${escapeHtml(lottery.minimumPoints || "0")}">
            </label>
            <label class="composer-choujiang-preview-inline-editor__field">
              <span>报名成本</span>
              <input class="composer-choujiang-preview-inline-editor__input" data-preview-inline-input="participationCost" type="number" min="0" value="${escapeHtml(lottery.participationCost || "0")}">
            </label>`;
  }

  if (fieldName === "description") {
    return `<label class="composer-choujiang-preview-inline-editor__field">
              <span>简单说明</span>
              <textarea class="composer-choujiang-preview-inline-editor__textarea" data-preview-inline-input="description" rows="3">${escapeHtml(lottery.description || "")}</textarea>
            </label>`;
  }

  if (fieldName === "startTime" || fieldName === "drawTime") {
    const raw = String(lottery[fieldName] || "").trim();
    const parts = raw.split(/[ T]/);
    const date = parts[0] || "";
    const clock = parts[1] || "";

    return `<label class="composer-choujiang-preview-inline-editor__field">
              <span>${fieldName === "startTime" ? "开始时间" : "开奖时间"}</span>
              <span class="composer-choujiang-preview-inline-editor__datetime">
                <input class="composer-choujiang-preview-inline-editor__input" data-preview-inline-input="${fieldName}Date" type="date" value="${escapeHtml(date)}">
                <input class="composer-choujiang-preview-inline-editor__input" data-preview-inline-input="${fieldName}Time" type="time" value="${escapeHtml(clock)}">
              </span>
            </label>`;
  }

  const name = fieldName === "winners" ? "winners" : fieldName === "name" ? "name" : "prize";
  const labels = { name: "活动名称", prize: "奖品", winners: "中奖名额" };
  const type = name === "winners" ? "number" : "text";

  return `<label class="composer-choujiang-preview-inline-editor__field">
            <span>${labels[name]}</span>
            <input class="composer-choujiang-preview-inline-editor__input" data-preview-inline-input="${name}" type="${type}"${type === "number" ? ' min="1"' : ""} value="${escapeHtml(lottery[name] || "")}">
          </label>`;
}

function normalizedPreviewInlineValue(input) {
  if (input.type === "number") {
    const parsed = Number.parseInt(input.value, 10);
    const minimum = Number.parseInt(input.getAttribute("min") || "0", 10);
    const fallback = Number.isFinite(minimum) ? minimum : 0;

    return String(Number.isFinite(parsed) && parsed >= fallback ? parsed : fallback);
  }

  return String(input.value || "").trim();
}

function showPreviewInlineError(editor, message) {
  let node = editor.querySelector(
    ".composer-choujiang-preview-inline-editor__error",
  );

  if (!node) {
    node = document.createElement("div");
    node.className = "composer-choujiang-preview-inline-editor__error";
    editor.appendChild(node);
  }

  node.textContent = message;
}

function openPreviewInlineEditor(node, target, fieldName, options) {
  if (!options.onFieldUpdate) {
    return;
  }

  if (document.querySelector(".choujiang-creation-modal")) {
    return;
  }

  const lottery = lotteryDataFromPreviewNode(node);
  node
    .querySelector(".composer-choujiang-preview-inline-editor")
    ?.remove();

  const editor = document.createElement("form");
  editor.className = "composer-choujiang-preview-inline-editor";
  editor.dataset.field = fieldName;
  editor.innerHTML = `${previewInlineInputHtml(fieldName, lottery)}
    <div class="composer-choujiang-preview-inline-editor__actions">
      <button class="btn btn-primary composer-choujiang-preview-inline-editor__save" type="submit">${escapeHtml(t("js.choujiang.save_settings_button", "Save"))}</button>
      <button class="btn btn-default composer-choujiang-preview-inline-editor__cancel" type="button">${escapeHtml(t("js.choujiang.cancel_button", "Cancel"))}</button>
    </div>`;

  editor.addEventListener("click", (event) => event.stopPropagation());
  editor.addEventListener("keydown", (event) => event.stopPropagation());
  editor.addEventListener("submit", (event) => {
    event.preventDefault();
    const updated = { ...lottery };

    const draft = {};
    editor.querySelectorAll("[data-preview-inline-input]").forEach((input) => {
      draft[input.dataset.previewInlineInput] = normalizedPreviewInlineValue(input);
    });

    Object.keys(draft).forEach((key) => {
      if (key.endsWith("Date") || key.endsWith("Time")) {
        return;
      }
      updated[key] = draft[key];
    });

    ["startTime", "drawTime"].forEach((field) => {
      const date = draft[field + "Date"];
      const clock = draft[field + "Time"];

      if (date || clock) {
        updated[field] = (date || "") + " " + (clock || "00:00");
      }
    });

    if (!String(updated.imageUrl || "").replace(/["\\]/g, "").trim()) {
      updated.imageUrl = null;
    }

    if (!String(updated.startTime || "").trim()) {
      showPreviewInlineError(editor, "请选择开始时间");
      return;
    }

    const drawMs = parseSiteTimeToMs(updated.drawTime, updated.timeZone);
    if (!Number.isFinite(drawMs) || drawMs <= Date.now()) {
      showPreviewInlineError(editor, "开奖时间已过，请选一个将来的时间");
      return;
    }

    const startMs = updated.startTime
      ? parseSiteTimeToMs(updated.startTime, updated.timeZone)
      : null;
    if (Number.isFinite(startMs) && startMs >= drawMs) {
      showPreviewInlineError(editor, "开始时间必须早于开奖时间");
      return;
    }

    options.onFieldUpdate(updated);
  });

  editor
    .querySelector(".composer-choujiang-preview-inline-editor__cancel")
    ?.addEventListener("click", () => editor.remove());

  // 插到字段所在行的下方，横跨整张卡。
  // 旧写法找的 .choujiang-card__row-content 在卡片里根本不存在（真实类名是 __row-body），
  // 找不到就退回塞进行内；而行是 flex，表单于是成了第三个横排元素，被挤到文字右边。
  const row = target.closest?.(".choujiang-card__row");
  if (row?.parentElement) {
    row.insertAdjacentElement("afterend", editor);
  } else {
    target.appendChild(editor);
  }
  editor
    .querySelector("[data-preview-inline-input]")
    ?.focus({ preventScroll: true });
}

function currentTopicIdFromLocation() {
  const match = window.location.pathname.match(/\/t\/(?:[^\/]+\/)?(\d+)/);

  return match ? Number.parseInt(match[1], 10) : null;
}

function bindComposerPreviewEditControls(element, options = {}) {
  if (!options.composerPreview) {
    return;
  }

  // 已开奖时结果块会变成结果卡，预览里也要把原始抽奖块藏掉，避免一帖两张卡
  const previewHasResultCard = element.querySelector(".choujiang-card--result") !== null;

  element.querySelectorAll(".composer-choujiang-node").forEach((node) => {
    if (previewHasResultCard) {
      node.remove();
      return;
    }
    
    const previewData = lotteryDataFromPreviewNode(node);
    node.dataset.description = previewData.description || "";
    const cookedBody = node.innerHTML;
    node.innerHTML = buildLegacyCardHtml(fieldsFromComposerNode(node), {
      composerPreview: true,
      descriptionHtml: cookedBody,
    });

    // 编辑已有帖子时，预览里也把真实参与者头像拉下来

    const previewTopicId = currentTopicIdFromLocation();

    if (previewTopicId) {

      refreshParticipantSummaries(previewTopicId, [node], options.api).catch(() => {});

    }


    if (!options.onEdit) {

      return;
    }

    if (node.dataset.choujiangPreviewEditBound === "1") {
      return;
    }

    node.dataset.choujiangPreviewEditBound = "1";
    // 卡片里齿轮实际带的类是 .choujiang-card__settings，旧选择器写的类名不存在，
    // 所以这枚齿轮一直是死按钮（点不动）。两个都查。
    const settingsButton = node.querySelector(
      ".choujiang-card__settings, .composer-choujiang-preview__settings-button",
    );

    const openEdit = () => {
      if (document.querySelector(".choujiang-creation-modal")) {
        return;
      }

      options.onEdit(lotteryDataFromPreviewNode(node));
    };

    if (settingsButton) {
      settingsButton.addEventListener("click", (event) => {
        event.stopPropagation();
        openEdit();
      });
    }

    node
      .querySelectorAll("[data-choujiang-preview-field]")
      .forEach((fieldTarget) => {
        if (fieldTarget.dataset.choujiangPreviewFieldBound === "1") {
          return;
        }

        fieldTarget.dataset.choujiangPreviewFieldBound = "1";
        const fieldName = fieldTarget.dataset.choujiangPreviewField;
        const openInline = (event) => {
          event.preventDefault();
          event.stopPropagation();
          openPreviewInlineEditor(node, fieldTarget, fieldName, options);
        };

        fieldTarget.addEventListener("click", openInline);
        fieldTarget.addEventListener("keydown", (event) => {
          if (event.key === "Enter" || event.key === " ") {
            openInline(event);
          }
        });
      });
  });
}

function renderComposerNodesAsCards(element, options = {}) {
  if (options.composerPreview) {
    return;
  }

  // 已开奖时结果块已经渲染成卡片，这里的抽奖块直接丢掉，避免两张卡
  const hasResultCard = element.querySelector(".choujiang-card--result") !== null;

  element.querySelectorAll(".composer-choujiang-node").forEach((node) => {
    if (hasResultCard) {
      node.remove();
      return;
    }

    node.outerHTML = buildLegacyCardHtml(fieldsFromComposerNode(node), {
      descriptionHtml: node.innerHTML,
    });
  });
}

export function renderChoujiangCards(element, api = null, options = {}) {
  const rawHtml = element.innerHTML;
  const modernRegex = /\[choujiang(?:\s+[^\]]*)?\][\s\S]*?\[\/choujiang\]/gi;
  const regex = /\[(抽奖|抽奖结果)\]([\s\S]*?)\[\/\1\]/g;
  const hasResultBlock = /\[抽奖结果\][\s\S]*?\[\/抽奖结果\]/.test(rawHtml);
  // 结果块本身不带图片，从同一个帖子的抽奖块里借用图片（块在渲染时已变成 data-image-url）
  const liveImageNode = element.querySelector(
    ".composer-choujiang-node[data-imageurl], .composer-choujiang-node[data-image-url]",
  );
  const liveImage = liveImageNode
    ? liveImageNode.getAttribute("data-imageurl") ||
      liveImageNode.getAttribute("data-image-url")
    : null;

  let newHtml = rawHtml;
  let modernMatch = modernRegex.exec(rawHtml);

  while (modernMatch !== null) {
    const lottery = parseChoujiangBlock(htmlToPlainText(modernMatch[0]));

    if (lottery) {
      // 已开奖的帖子首楼同时有抽奖块和结果块：只渲染结果卡，不要再来一张「进行中」
      const replacement = hasResultBlock
        ? ""
        : options.composerPreview
          ? composerPreviewNodeHtml(lottery)
          : buildLegacyCardHtml(fieldsFromModernLottery(lottery), {
              composerPreview: false,
            });

      // 用函数形式替换：抽奖名里出现 $& / $' 这类字符时，字符串形式会被当成替换模式
      newHtml = newHtml.replace(modernMatch[0], () => replacement);
    }

    modernMatch = modernRegex.exec(rawHtml);
  }

  let match = regex.exec(rawHtml);

  while (match !== null) {
    const blockType = match[1];
    // 结果块是拼进帖子正文的，DOM 里已经是转义过的文本，先解码再解析，否则 & 会被转义两次
    const fields = parseFields(htmlToPlainText(match[2]));

    if (blockType === "抽奖结果" && !fields.活动图片 && liveImage) {
      fields.活动图片 = liveImage;
    }
    const replacement =
      hasResultBlock && blockType === "抽奖"
        ? ""
        : blockType === "抽奖结果"
          ? buildLegacyResultCardHtml(fields, {
              composerPreview: options.composerPreview,
            })
          : buildLegacyCardHtml(fields, {
              composerPreview: options.composerPreview,
            });

    newHtml = newHtml.replace(match[0], () => replacement);
    match = regex.exec(rawHtml);
  }

  if (newHtml !== rawHtml) {
    element.innerHTML = newHtml;
  }

  if (element.querySelector(".choujiang-card")) {
    // 抽奖帖同时是 events 事件；events 自己那张卡让位，只显示抽奖卡
    element.classList.add("has-choujiang");
  }
  applyNativeLocalDates(element, api);
  renderComposerNodesAsCards(element, options);
  bindCreatorRows(element);
  bindParticipantSummaries(element, api);
  bindLegacyResultInteractions(element, api);
  bindComposerPreviewEditControls(element, options);
  // 兜底：预览里如果结果卡已经有了，就把剩下的原始抽奖卡收起来，别出现两张
  if (
    options.composerPreview &&
    element.querySelector(".choujiang-card--result")
  ) {
    element.querySelectorAll(".composer-choujiang-node").forEach((node) => {
      node.remove();
    });
  }
  if (element.querySelector(".choujiang-card")) {
    // 抽奖帖同时是 events 事件；events 自己那张卡让位，只显示抽奖卡
    element.classList.add("has-choujiang");
  }
  applyNativeLocalDates(element, api);
}

/**
 * 给富文本编辑器里的抽奖节点用：把节点属性渲染成和帖子卡片同一套结构（events 卡片），
 * 字段带 data-choujiang-preview-field 便于点开编辑，右上角带齿轮。
 */
export function buildEditorLotteryCard(attrs = {}, description = "") {
  return buildLegacyCardHtml(
    {
      抽奖名称: attrs.name,
      活动奖品: attrs.prize,
      获奖人数: attrs.winners,
      开始时间: attrs.startTime,
      开奖时间: attrs.drawTime,
      时区: attrs.timeZone,
      最低积分: attrs.minimumPoints,
      参与成本: attrs.participationCost,
      活动图片: attrs.imageUrl,
      简单说明: description,
    },
    { composerPreview: true },
  );
}




