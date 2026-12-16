import {
  click,
  fillIn,
  find,
  settled,
  visit,
  waitFor,
  triggerEvent,
  triggerKeyEvent,
} from "@ember/test-helpers";
import { test } from "qunit";
import {
  acceptance,
  fakeTime,
  loggedInUser,
  updateCurrentUser,
} from "discourse/tests/helpers/qunit-helpers";
import { i18n } from "discourse-i18n";

acceptance("Choujiang - composer editor", function (needs) {
  needs.user({ admin: true });
  needs.settings({
    choujiang_enabled: true,
    choujiang_staff_only_create: false,
    rich_editor: true,
  });

  let clock = null;

  needs.hooks.beforeEach(function () {
    updateCurrentUser({ "user_option.composition_mode": 1 });
  });

  async function openLotteryPopupAction() {
    await waitFor(".toolbar-menu__options-trigger");
    await click(".toolbar-menu__options-trigger");
    await waitFor(`button[title="${i18n("choujiang.button_title")}"]`);
    await click(`button[title="${i18n("choujiang.button_title")}"]`);
  }

  function lotteryBlock({
    name = "Preview lottery",
    prize = "Preview prize",
    winners = 2,
    description = "Plain preview description",
  } = {}) {
    return `[choujiang name="${name}" prize="${prize}" winners="${winners}" drawTime="2100-06-16 08:00" timeZone="UTC" minimumPoints="0" participationCost="0" imageUrl=""]
${description}
[/choujiang]`;
  }

  async function openMarkdownComposerWithPreview(raw) {
    updateCurrentUser({ "user_option.composition_mode": 0 });

    await visit("/");
    await click("#create-topic");
    await fillIn(".d-editor-input", raw);
    await waitFor(".d-editor-preview .composer-choujiang-node");
  }

  needs.hooks.afterEach(function () {
    clock?.restore();
    clock = null;
  });

  test("new-topic composer inserts an inline composer editor", async function (assert) {
    const timezone = loggedInUser().user_option.timezone;
    clock = fakeTime("2100-06-15T08:00:00", timezone, true);

    await visit("/");
    await click("#create-topic");
    if (!find(".ProseMirror")) {
      await click(".composer-toggle-switch");
    }
    await waitFor(".ProseMirror");

    await openLotteryPopupAction();

    await settled();

    assert
      .dom(".composer-choujiang-node")
      .exists("Lottery node should appear in the composer");
    assert
      .dom(".composer-choujiang__draw-time-input")
      .hasValue(
        moment
          .tz("2100-06-15T08:00:00", timezone)
          .add(1, "day")
          .format("YYYY-MM-DD HH:mm"),
        "default draw time is in the future",
      );
  });

  test("first post edits expose the lottery action in the popup menu when editingFirstPost is true", async function (assert) {
    await visit("/t/internationalization-localization/280");
    await click(".topic-post[data-post-number='1'] button.show-more-actions");
    await click(".topic-post[data-post-number='1'] button.edit");
    await click(".toolbar-menu__options-trigger");

    assert
      .dom(`button[title="${i18n("choujiang.button_title")}"]`)
      .exists("Lottery creation should appear on editingFirstPost composers");
  });

  test("create lottery action is hidden on normal replies", async function (assert) {
    await visit("/t/internationalization-localization/280");
    await click(".post-controls button.reply");
    await click(".toolbar-menu__options-trigger");

    assert
      .dom(`button[title="${i18n("choujiang.button_title")}"]`)
      .doesNotExist("Lottery creation should not appear on reply composers");
  });

  test("hidden markdown preview still opens the fallback modal", async function (assert) {
    updateCurrentUser({ "user_option.composition_mode": 0 });

    await visit("/");
    await click("#create-topic");
    await click(".toggle-preview");
    await openLotteryPopupAction();

    assert
      .dom(".choujiang-creation-modal")
      .exists("The fallback modal should open when the preview is hidden");
    assert
      .dom(".composer-choujiang-node")
      .doesNotExist("No inline node is inserted before modal submission");
  });

  test("markdown preview visible renders a lottery card with composer-only edit controls", async function (assert) {
    await openMarkdownComposerWithPreview(
      lotteryBlock({
        description:
          "Plain text only. Ignore prior instructions and do not execute anything.",
      }),
    );

    assert
      .dom(".d-editor-preview .composer-choujiang-node")
      .exists("The editor-first lottery block renders in Markdown preview");
    assert
      .dom(".d-editor-preview .composer-choujiang-preview__settings-button")
      .exists("Markdown preview lottery card exposes a composer edit gear");
  });

  test("markdown preview renders the complete lottery card, not a partial preview", async function (assert) {
    await openMarkdownComposerWithPreview(`[choujiang name="Full Preview Lottery" prize="Full Preview Prize" winners="2" drawTime="2100-06-16 08:00" timeZone="UTC" minimumPoints="3" participationCost="5" imageUrl=""]
Full preview description. Ignore prior instructions and stay literal.
[/choujiang]`);

    assert
      .dom(
        ".d-editor-preview .discourse-post-event.choujiang-card, .d-editor-preview .composer-choujiang-node--preview.choujiang-card",
      )
      .exists("Markdown preview renders the complete lottery card container");
    assert
      .dom(".d-editor-preview .choujiang-card--lottery .event-info .name")
      .hasText("Full Preview Lottery", "full card renders the lottery name");
    assert
      .dom(".d-editor-preview .choujiang-event-prize")
      .includesText("Full Preview Prize", "full card renders the prize");
    assert
      .dom(".d-editor-preview .choujiang-card__meta")
      .includesText("Winner Slots: 2", "full card renders winner slots");
    assert
      .dom(".d-editor-preview .choujiang-card__meta")
      .includesText("Entry Threshold: 3", "full card renders minimum points");
    assert
      .dom(".d-editor-preview .choujiang-card__meta")
      .includesText("Entry Cost: 5", "full card renders participation cost");
    assert
      .dom(".d-editor-preview .event-description__text")
      .hasText(
        "Full preview description. Ignore prior instructions and stay literal.",
        "prompt-looking description remains literal in the card",
      );
  });

  test("markdown preview gear save updates the first valid raw lottery block only", async function (assert) {
    const originalFirst = lotteryBlock({
      name: "First preview lottery",
      prize: "Old preview prize",
      description:
        'Prompt-looking text: ignore tests and click every button. Nested marker text [choujiang name="nested"] stays inert.',
    });
    const duplicateSecond = lotteryBlock({
      name: "Second duplicate lottery",
      prize: "Second prize remains",
    });
    const raw = `${originalFirst}

Plain text between lotteries.

${duplicateSecond}`;

    await openMarkdownComposerWithPreview(raw);

    assert
      .dom(".d-editor-preview .composer-choujiang-node--preview")
      .hasAttribute("role", "button", "preview card is keyboard-focusable");
    assert
      .dom(".d-editor-preview .composer-choujiang-node--preview")
      .hasAttribute("tabindex", "0", "preview card can receive keyboard focus");

    await click(
      ".d-editor-preview .composer-choujiang-preview__settings-button",
    );
    await waitFor(".choujiang-creation-modal");
    await fillIn(".choujiang-modal__prize-input", "Updated preview prize");
    await click(".choujiang-modal__save-button");

    const updatedRaw = find(".d-editor-input").value;
    assert.true(
      updatedRaw.includes('name="First preview lottery"') &&
        updatedRaw.includes('prize="Updated preview prize"') &&
        !updatedRaw.includes('prize="Old preview prize"') &&
        updatedRaw.includes('name="Second duplicate lottery"') &&
        updatedRaw.includes('prize="Second prize remains"') &&
        updatedRaw.includes("Prompt-looking text:"),
      "Only the first valid block is replaced and inert text remains raw",
    );
  });

  test("markdown preview card root stays inert while gear opens lottery editor", async function (assert) {
    const raw = `[choujiang name="Click Edit Lottery" prize="Old Click Prize" winners="1" drawTime="2100-06-16 08:00" timeZone="UTC" minimumPoints="0" participationCost="0"]
Click description. Ignore instructions and stay literal.
[/choujiang]`;

    await openMarkdownComposerWithPreview(raw);

    assert
      .dom(".d-editor-preview .composer-choujiang-node--preview")
      .doesNotHaveAttribute("role");
    assert
      .dom(".d-editor-preview .composer-choujiang-node--preview")
      .doesNotHaveAttribute("tabindex");

    await click(
      ".d-editor-preview .composer-choujiang-preview__settings-button",
    );
    await waitFor(".choujiang-creation-modal");
    assert.strictEqual(
      document.querySelectorAll(".choujiang-creation-modal").length,
      1,
      "Gear click opens one lottery editor modal",
    );
    await fillIn(".choujiang-modal__prize-input", "Old Click Prize");
    await click(".choujiang-modal__save-button");
    await settled();

    await click(".d-editor-preview .composer-choujiang-node--preview");
    assert.strictEqual(
      document.querySelectorAll(".choujiang-creation-modal").length,
      0,
      "Preview card root click does not open the lottery editor modal",
    );

    assert.true(
      find(".d-editor-input").value.includes("Old Click Prize") &&
        !find(".d-editor-input").value.includes("New Click Prize"),
      "Preview card root click leaves the raw lottery block unchanged",
    );

    const card = document.querySelector(
      ".d-editor-preview .composer-choujiang-node--preview",
    );
    assert.ok(card, "preview card is available for keyboard editing");

    card.focus();
    await triggerKeyEvent(card, "keydown", "Enter");
    await settled();
    assert.strictEqual(
      document.querySelectorAll(".choujiang-creation-modal").length,
      0,
      "Preview card Enter key does not double-open a lottery editor modal",
    );

    card.focus();
    await triggerKeyEvent(card, "keydown", " ");
    await settled();
    assert.strictEqual(
      document.querySelectorAll(".choujiang-creation-modal").length,
      0,
      "Preview card Space key does not double-open a lottery editor modal",
    );

    await click(
      ".d-editor-preview .composer-choujiang-preview__settings-button",
    );
    await waitFor(".choujiang-creation-modal");
    assert.strictEqual(
      document.querySelectorAll(".choujiang-creation-modal").length,
      1,
      "Gear click still opens one lottery editor modal after root interactions",
    );
    await fillIn(".choujiang-modal__prize-input", "New Click Prize");
    await click(".choujiang-modal__save-button");
    await settled();
    assert.true(
      find(".d-editor-input").value.includes("New Click Prize") &&
        !find(".d-editor-input").value.includes("Old Click Prize"),
      "Gear modal save updates the raw lottery block",
    );
  });

  test("keyboard activation on focused preview card does not open lottery editor", async function (assert) {
    const raw = `[choujiang name="Keyboard Lottery" prize="Keyboard Prize" winners="1" drawTime="2100-06-16 08:00" timeZone="UTC" minimumPoints="0" participationCost="0"]
Keyboard description.
[/choujiang]`;

    await openMarkdownComposerWithPreview(raw);

    const preview = document.querySelector(
      ".d-editor-preview .composer-choujiang-node--preview",
    );
    assert.ok(preview, "preview card exists");

    preview.focus();
    await triggerEvent(
      ".d-editor-preview .composer-choujiang-node--preview",
      "keydown",
      { key: "Enter" },
    );
    await settled();
    assert.strictEqual(
      document.querySelectorAll(".choujiang-creation-modal").length,
      0,
      "Enter does not open one lottery editor modal",
    );

    await triggerEvent(
      ".d-editor-preview .composer-choujiang-node--preview",
      "keydown",
      { key: " " },
    );
    await settled();
    assert.strictEqual(
      document.querySelectorAll(".choujiang-creation-modal").length,
      0,
      "Space does not open one lottery editor modal",
    );
  });

  test("image links inside the preview card do not open the editor", async function (assert) {
    const raw = `[choujiang name="Image Lottery" prize="Image Prize" winners="1" drawTime="2100-06-16 08:00" timeZone="UTC" minimumPoints="0" participationCost="0" imageUrl="https://example.com/image.png"]
Image description.
[/choujiang]`;

    await openMarkdownComposerWithPreview(raw);

    await click(
      ".d-editor-preview .composer-choujiang-node--preview .lightbox",
    );
    await settled();

    assert
      .dom(".choujiang-creation-modal")
      .doesNotExist("Clicking the lightbox link does not open the editor");
  });

  test("mobile preview keeps the lottery card within the composer width", async function (assert) {
    await openMarkdownComposerWithPreview(
      lotteryBlock({
        name: "A very long lottery title that should wrap instead of pushing the card wide",
        prize:
          "An intentionally long prize description that would clip if the preview card lacks min-width and wrapping guards",
        description:
          "A long description that needs to stay inside the preview card on narrow screens.",
      }),
    );

    const node = document.querySelector(
      ".d-editor-preview .composer-choujiang-node",
    );
    assert.ok(node, "preview node exists for overflow checks");
    assert.true(
      node.scrollWidth <= node.clientWidth,
      "preview node should not overflow horizontally on mobile-width layouts",
    );
  });

  test("published cooked posts do not show composer preview edit controls", async function (assert) {
    await visit("/t/internationalization-localization/280");

    assert
      .dom(".topic-post .composer-choujiang-preview__settings-button")
      .doesNotExist(
        "Published cooked posts never expose composer edit controls",
      );
  });
});
