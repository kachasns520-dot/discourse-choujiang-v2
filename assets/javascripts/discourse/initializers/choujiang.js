import { apiInitializer } from "discourse/lib/api";
import ChoujiangModal from "../components/choujiang-modal.gjs";
import {
  replaceFirstChoujiangBlock,
  serializeChoujiangBlock,
} from "../lib/choujiang-block.js";
import { installCurrentUserPointsSync } from "../lib/choujiang-points.js";
import { renderChoujiangCards } from "../lib/choujiang-renderer.js";
import { cacheSiteSettingsFromApi, siteSetting } from "../lib/choujiang-settings.js";
import { normalizeSiteTimeInput } from "../lib/choujiang-time.js";

function composerModelFrom(context) {
  const composerModel =
    context?.outletArgs?.composer || context?.composer?.model || null;

  return composerModel || context?.model || context || null;
}

function canCreateLotteryInComposer(context) {
  const composerModel = composerModelFrom(context);

  if (!composerModel || composerModel.replyingToTopic) {
    return false;
  }

  return Boolean(
    composerModel.topicFirstPost ||
    composerModel.creatingTopic ||
    composerModel.editingFirstPost ||
    (composerModel.editingPost && composerModel.post?.post_number === 1),
  );
}

function currentTimeZone(api) {
  return (
    api.getCurrentUser?.()?.user_option?.timezone ||
    siteSetting("choujiang_timezone") ||
    window.moment?.tz?.guess?.() ||
    "Asia/Shanghai"
  );
}

function futureDrawTime(timeZone) {
  const moment = window.moment;

  if (moment?.tz) {
    return moment.tz(timeZone).add(1, "day").format("YYYY-MM-DD HH:mm");
  }

  const date = new Date(Date.now() + 24 * 60 * 60 * 1000);
  return normalizeSiteTimeInput(date.toISOString().slice(0, 16));
}

function currentSiteTime(timeZone) {
  const moment = window.moment;

  if (moment?.tz) {
    return moment.tz(timeZone).format("YYYY-MM-DD HH:mm");
  }

  return normalizeSiteTimeInput(new Date().toISOString().slice(0, 16));
}

function defaultLotteryData(api) {
  const timeZone = currentTimeZone(api);

  return {
    name: "抽奖",
    prize: "奖品",
    winners: 1,
    startTime: currentSiteTime(timeZone),
    drawTime: futureDrawTime(timeZone),
    timeZone,
    minimumPoints: 0,
    participationCost: 0,
    description: "",
    imageUrl: null,
  };
}

function defaultLotteryBlock(api) {
  return serializeChoujiangBlock(defaultLotteryData(api));
}

function previewVisible(api) {
  const composer = api.container.lookup("service:composer");

  return Boolean(composer?.isPreviewVisible);
}

function richEditorActive(api) {
  const siteSettings = api.container.lookup("service:site-settings");

  return Boolean(
    siteSettings?.rich_editor && api.getCurrentUser?.()?.useRichEditor,
  );
}

function openFallbackModal(api, toolbarEvent) {
  const modal = api.container.lookup("service:modal");

  modal.show(ChoujiangModal, {
    model: {
      insertText: (text) => toolbarEvent.addText(text),
      timeZone: currentTimeZone(api),
    },
  });
}

function updateComposerRawText(raw) {
  const textarea = document.querySelector(".d-editor-input");

  if (!textarea) {
    return;
  }

  textarea.value = raw;
  textarea.dispatchEvent(new Event("input", { bubbles: true }));
  textarea.dispatchEvent(new Event("change", { bubbles: true }));
}

function currentComposerRawText(api) {
  const composer = api.container.lookup("service:composer");

  return (
    document.querySelector(".d-editor-input")?.value ||
    composer?.model?.reply ||
    composer?.reply ||
    ""
  );
}

function openPreviewEditModal(api, lottery) {
  const modal = api.container.lookup("service:modal");

  modal.show(ChoujiangModal, {
    model: {
      data: lottery,
      onUpdate: (updatedLottery) => updatePreviewLottery(api, updatedLottery),
    },
  });
}

function updatePreviewLottery(api, updatedLottery) {
  updateComposerRawText(
    replaceFirstChoujiangBlock(
      currentComposerRawText(api),
      serializeChoujiangBlock(updatedLottery),
    ),
  );
}

function createLottery(api, toolbarEvent) {
  if (!toolbarEvent?.addText) {
    return;
  }

  if (
    richEditorActive(api) &&
    toolbarEvent.commands?.insertChoujiangLottery?.(defaultLotteryData(api))
  ) {
    return;
  }

  if (previewVisible(api)) {
    toolbarEvent.addText(defaultLotteryBlock(api));
  } else {
    openFallbackModal(api, toolbarEvent);
  }
}

export default apiInitializer((api) => {
  cacheSiteSettingsFromApi(api);

  // 抽奖日程由 Kpann Sidebar 组件按后台开关放进侧边栏，
  // 组件位置：assets/javascripts/discourse/components/choujiang-schedule.gjs，
  // 侧边栏用 component 名直接解析，不需要在这里挂 outlet。
  installCurrentUserPointsSync(api);

  api.decorateCookedElement(
    (element) => {
      renderChoujiangCards(element, api);
    },
    { id: "discourse-choujiang-card-render", onlyStream: true },
  );

  api.decorateCookedElement(
    (element) => {
      if (!element.classList.contains("d-editor-preview")) {
        return;
      }

      renderChoujiangCards(element, api, {
        composerPreview: true,
        onEdit: (lottery) => openPreviewEditModal(api, lottery),
        onFieldUpdate: (lottery) => updatePreviewLottery(api, lottery),
      });
    },
    { id: "discourse-choujiang-preview-card-editor" },
  );

  if (api.addComposerToolbarPopupMenuOption) {
    api.addComposerToolbarPopupMenuOption({
      action: (toolbarEvent) => createLottery(api, toolbarEvent),
      condition: canCreateLotteryInComposer,
      group: "insertions",
      icon: "gift",
      label: "choujiang.button_title",
    });

    return;
  }

  if (api.onToolbarCreate) {
    api.onToolbarCreate((toolbar) => {
      toolbar.addButton({
        id: "choujiang_button",
        group: "extras",
        icon: "gift",
        title: "choujiang.button_title",
        condition: canCreateLotteryInComposer,
        perform: (event) => createLottery(api, event),
      });
    });
  }
});