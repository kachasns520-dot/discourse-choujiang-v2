import { module, test } from "qunit";
import { i18n } from "discourse-i18n";

module("Unit | lib | choujiang locales", function () {
  test("new composer locale keys resolve in EN and ZH", function (assert) {
    assert.strictEqual(
      i18n("choujiang.placeholders.name"),
      "e.g., Summer 2025 Giveaway",
      "English inline placeholder exists"
    );
    assert.strictEqual(
      i18n("choujiang.preview_edit_label"),
      "Edit preview lottery",
      "English preview edit label exists"
    );
    assert.strictEqual(
      i18n("choujiang.errors.invalid_time"),
      "Invalid time format",
      "English validation message exists"
    );
    assert.strictEqual(
      i18n("choujiang.placeholders.name", {}, "zh_CN"),
      "例如：2025暑期大抽奖",
      "Chinese inline placeholder exists"
    );
    assert.strictEqual(
      i18n("choujiang.preview_edit_label", {}, "zh_CN"),
      "编辑预览抽奖",
      "Chinese preview edit label exists"
    );
  });
});
