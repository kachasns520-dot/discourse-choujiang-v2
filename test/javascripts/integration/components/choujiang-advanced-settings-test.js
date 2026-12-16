import { click, fillIn, render, settled } from "@ember/test-helpers";
import { hbs } from "ember-cli-htmlbars";
import { module, test } from "qunit";
import ChoujiangEditorNode from "discourse/plugins/discourse-choujiang/discourse/components/choujiang-editor-node";
import ChoujiangModal from "discourse/plugins/discourse-choujiang/discourse/components/choujiang-modal";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";

module(
  "Integration | Component | choujiang advanced settings",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.beforeEach(function () {
      window.settings = {
        ...(window.settings || {}),
        authorized_extensions: "jpg|jpeg|png|gif|webp",
        authorized_extensions_for_staff: "jpg|jpeg|png|gif|webp",
        choujiang_max_minimum_points: 1000000,
        choujiang_max_participation_cost: 10000,
        choujiang_max_winners: 100,
        choujiang_timezone: "Asia/Shanghai",
      };

      this.ChoujiangModal = ChoujiangModal;
      this.ChoujiangEditorNode = ChoujiangEditorNode;
      this.closeModalCalls = 0;
      this.closeModal = () => {
        this.closeModalCalls += 1;
      };
    });

    async function renderModal(context, model) {
      context.model = model;

      await render(hbs`
      <this.ChoujiangModal
        @closeModal={{this.closeModal}}
        @model={{this.model}}
      />
    `);
    }

    async function fillValidLotteryForm({
      name = "Launch Draw",
      prize = "Gift Card",
      winners = "3",
      drawTime = "2099-01-02T10:30",
      minimumPoints = "25",
      participationCost = "5",
      description = "Description with nested [choujiang] marker",
    } = {}) {
      await fillIn(".choujiang-modal__name-input", name);
      await fillIn(".choujiang-modal__prize-input", prize);
      await fillIn(".choujiang-modal__winners-input", winners);
      await fillIn(".choujiang-modal__time-input", drawTime);
      await fillIn(".choujiang-modal__points-input", minimumPoints);
      await fillIn(".choujiang-modal__cost-input", participationCost);
      await fillIn(".choujiang-modal__textarea", description);
    }

    test("saving existing lottery settings calls model.onUpdate and preserves image data", async function (assert) {
      assert.expect(11);

      const updated = [];
      const inserted = [];

      await renderModal(this, {
        imageUrl: "https://example.com/prize.png",
        insertText(text) {
          inserted.push(text);
        },
        onUpdate(data) {
          updated.push(data);
        },
      });

      assert
        .dom(".choujiang-modal__image-uploader")
        .exists("image uploader remains available in advanced settings");

      await fillValidLotteryForm({
        participationCost: "-7",
      });
      await click(".choujiang-modal__save-button");
      await settled();

      assert.strictEqual(updated.length, 1, "model.onUpdate receives one save");
      assert.strictEqual(inserted.length, 0, "save does not insert raw text");
      assert.strictEqual(updated[0].name, "Launch Draw");
      assert.strictEqual(updated[0].prize, "Gift Card");
      assert.strictEqual(updated[0].winners, 3);
      assert.strictEqual(updated[0].drawTime, "2099-01-02 10:30");
      assert.strictEqual(updated[0].timeZone, "Asia/Shanghai");
      assert.strictEqual(updated[0].minimumPoints, 25);
      assert.strictEqual(
        updated[0].participationCost,
        0,
        "negative cost is clamped",
      );
      assert.strictEqual(updated[0].imageUrl, "https://example.com/prize.png");
      assert.strictEqual(this.closeModalCalls, 1, "modal closes after save");
    });

    test("fallback save inserts an editor-first choujiang block", async function (assert) {
      assert.expect(7);

      const inserted = [];

      await renderModal(this, {
        insertText(text) {
          inserted.push(text);
        },
      });

      await fillValidLotteryForm();
      await click(".choujiang-modal__save-button");
      await settled();

      assert.strictEqual(
        inserted.length,
        1,
        "fallback inserts one markdown block",
      );
      assert.true(
        inserted[0].startsWith("[choujiang "),
        "uses editor-first block syntax",
      );
      assert.true(
        inserted[0].includes('name="Launch Draw"'),
        "serializes name as an attribute",
      );
      assert.true(
        inserted[0].includes('prize="Gift Card"'),
        "serializes prize as an attribute",
      );
      assert.true(
        inserted[0].includes('winners="3"'),
        "serializes winner count",
      );
      assert.true(
        inserted[0].includes("[ choujiang] marker"),
        "description marker is sanitized",
      );
      assert.false(
        inserted[0].includes("[抽奖]"),
        "does not insert legacy raw text",
      );
    });

    test("delete confirmation only calls model.onDelete after confirmation", async function (assert) {
      assert.expect(2);

      const deleted = [];

      await renderModal(this, {
        onDelete() {
          deleted.push("deleted");
        },
      });

      await click(".choujiang-modal__delete-button");
      await click(".choujiang-modal__delete-cancel");

      assert.strictEqual(deleted.length, 0, "cancel leaves lottery intact");

      await click(".choujiang-modal__delete-button");
      await click(".choujiang-modal__delete-confirm");

      assert.strictEqual(deleted.length, 1, "confirm deletes the lottery");
    });

    test("gear button opens advanced settings for the selected editor node", async function (assert) {
      assert.expect(2);

      const attrs = {
        name: "Inline Draw",
        prize: "Poster",
        winners: "2",
        drawTime: "2099-03-04 11:00",
        timeZone: "Asia/Shanghai",
        minimumPoints: "0",
        participationCost: "0",
        imageUrl: "",
      };
      const opened = [];

      this.node = { attrs };
      this.getPos = () => 0;
      this.view = {
        state: {
          doc: {
            nodeAt() {
              return {
                attrs,
                content: { size: 0 },
                textBetween() {
                  return "";
                },
              };
            },
          },
        },
        dispatch() {},
        focus() {},
      };
      this.openAdvancedSettings = (data) => {
        opened.push(data);
      };

      await render(hbs`
      <this.ChoujiangEditorNode
        @getPos={{this.getPos}}
        @node={{this.node}}
        @openAdvancedSettings={{this.openAdvancedSettings}}
        @view={{this.view}}
      />
    `);

      await click(".composer-choujiang__settings-button");

      assert.strictEqual(opened.length, 1, "gear opens advanced settings");
      assert.deepEqual(opened[0], attrs, "selected node attrs seed the modal");
    });
  },
);
