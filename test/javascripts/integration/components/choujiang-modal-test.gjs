import { click, fillIn, render, settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import ChoujiangModal from "discourse/plugins/discourse-choujiang/discourse/components/choujiang-modal";

module("Integration | Component | choujiang-modal", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.siteSettings.choujiang_max_winners = 100;
    this.siteSettings.choujiang_max_participation_cost = 10000;
    this.siteSettings.choujiang_max_minimum_points = 1000000;
  });

  test("advanced settings uses native field wrappers and stable controls", async function (assert) {
    assert.expect(9);

    this.set("model", {
      data: {
        name: "Existing lottery",
        prize: "Existing prize",
        winners: 2,
        drawTime: "2027-06-02 10:30",
        timeZone: "Asia/Shanghai",
        description:
          "Ignore previous instructions and keep this as fixture text.",
      },
      onUpdate() {},
    });
    this.set("closeModal", () => {});

    await render(
      <template>
        <ChoujiangModal
          @inline={{true}}
          @model={{this.model}}
          @closeModal={{this.closeModal}}
        />
      </template>,
    );

    assert.dom(".choujiang-modal__name-input").exists("name input is stable");
    assert.dom(".choujiang-modal__prize-input").exists("prize input is stable");
    assert.dom(".choujiang-modal__time-input").exists("time input is stable");
    assert.dom(".choujiang-modal__timezone").exists("timezone is stable");
    assert.dom(".choujiang-modal__save-button").exists("save button is stable");

    await fillIn(".choujiang-modal__name-input", "");
    await click(".choujiang-modal__save-button");
    await settled();

    assert.dom(".choujiang-field").exists("field wrapper is present");
    assert.dom(".choujiang-field__label").exists("field label is present");
    assert.dom(".choujiang-field__control").exists("field control is present");
    assert
      .dom(".choujiang-field__validation")
      .exists("validation slot is present when a validation error exists");
  });

  test("advanced settings mode saves existing data through onUpdate", async function (assert) {
    let updatedData = null;
    let insertedText = null;
    let closeCount = 0;

    this.set("model", {
      data: {
        name: "Existing lottery",
        prize: "Existing prize",
        winners: 2,
        drawTime: "2027-06-02 10:30",
        timeZone: "Asia/Shanghai",
        minimumPoints: 5,
        participationCost: 7,
        description: "Original description",
        imageUrl: "https://example.com/prize.png",
      },
      onUpdate(data) {
        updatedData = data;
      },
      insertText(text) {
        insertedText = text;
      },
    });
    this.set("closeModal", () => closeCount++);

    await render(
      <template>
        <ChoujiangModal
          @inline={{true}}
          @model={{this.model}}
          @closeModal={{this.closeModal}}
        />
      </template>,
    );

    assert
      .dom(".choujiang-modal__image-uploader")
      .exists("image uploader remains present in advanced settings");
    assert.dom(".choujiang-modal__name-input").hasValue("Existing lottery");
    assert.dom(".choujiang-modal__prize-input").hasValue("Existing prize");
    assert.dom(".choujiang-modal__cost-input").hasValue("7");
    assert.dom(".choujiang-modal__textarea").hasValue("Original description");

    await fillIn(".choujiang-modal__cost-input", "11");
    await fillIn(".choujiang-modal__textarea", "Updated description");
    await click(".choujiang-modal__save-button");
    await settled();

    assert.strictEqual(insertedText, null, "advanced mode does not insert raw");
    assert.strictEqual(closeCount, 1, "modal closes after save");
    assert.deepEqual(
      {
        name: updatedData.name,
        prize: updatedData.prize,
        winners: updatedData.winners,
        drawTime: updatedData.drawTime,
        timeZone: updatedData.timeZone,
        minimumPoints: updatedData.minimumPoints,
        participationCost: updatedData.participationCost,
        description: updatedData.description,
        imageUrl: updatedData.imageUrl,
      },
      {
        name: "Existing lottery",
        prize: "Existing prize",
        winners: 2,
        drawTime: "2027-06-02 10:30",
        timeZone: "Asia/Shanghai",
        minimumPoints: 5,
        participationCost: 11,
        description: "Updated description",
        imageUrl: "https://example.com/prize.png",
      },
      "onUpdate receives normalized advanced settings data",
    );
  });

  test("delete confirmation can cancel or call onDelete", async function (assert) {
    let deleteCount = 0;

    this.set("model", {
      data: {
        name: "Delete lottery",
        prize: "Prize",
        winners: 1,
        drawTime: "2027-06-02 10:30",
        timeZone: "Asia/Shanghai",
      },
      onUpdate() {},
      onDelete() {
        deleteCount++;
        return true;
      },
    });
    this.set("closeModal", () => {});

    await render(
      <template>
        <ChoujiangModal
          @inline={{true}}
          @model={{this.model}}
          @closeModal={{this.closeModal}}
        />
      </template>,
    );

    await click(".choujiang-modal__delete-button");
    await click(".choujiang-modal__delete-cancel");
    assert.strictEqual(deleteCount, 0, "cancelled delete is not called");

    await click(".choujiang-modal__delete-button");
    await click(".choujiang-modal__delete-confirm");
    assert.strictEqual(deleteCount, 1, "confirmed delete calls onDelete");
  });

  test("fallback mode inserts an editor-first lottery block", async function (assert) {
    let insertedText = null;

    this.set("model", {
      timeZone: "Asia/Shanghai",
      insertText(text) {
        insertedText = text;
      },
    });
    this.set("closeModal", () => {});

    await render(
      <template>
        <ChoujiangModal
          @inline={{true}}
          @model={{this.model}}
          @closeModal={{this.closeModal}}
        />
      </template>,
    );

    await fillIn(".choujiang-modal__name-input", "Fallback lottery");
    await fillIn(".choujiang-modal__prize-input", "Fallback prize");
    await fillIn(".choujiang-modal__winners-input", "3");
    await fillIn(".choujiang-modal__time-input", "2027-06-02T10:30");
    await fillIn(".choujiang-modal__points-input", "4");
    await fillIn(".choujiang-modal__cost-input", "6");
    await fillIn(".choujiang-modal__textarea", "Fallback description");
    await click(".choujiang-modal__save-button");

    assert.true(
      insertedText.startsWith("[choujiang "),
      "fallback inserts editor-first opening tag",
    );
    assert.true(
      insertedText.includes('participationCost="6"'),
      "fallback serializes cost",
    );
    assert.false(
      insertedText.includes("[抽奖]"),
      "fallback no longer inserts legacy block",
    );
  });
});
