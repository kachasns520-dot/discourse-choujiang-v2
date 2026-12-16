import { module, test } from "qunit";
import { click, fillIn, settled, triggerEvent } from "@ember/test-helpers";
import {
  registerRichEditorExtension,
  resetRichEditorExtensions,
} from "discourse/lib/composer/rich-editor-extensions";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import {
  setupRichEditor,
  testMarkdown,
} from "discourse/tests/helpers/rich-editor-helper";
import { choujiangRichEditorExtension } from "discourse/plugins/discourse-choujiang/discourse/pre-initializers/choujiang-rich-editor-extension";

module("Integration | Component | choujiang-editor-node", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.siteSettings.rich_editor = true;

    return resetRichEditorExtensions().then(() => {
      registerRichEditorExtension(choujiangRichEditorExtension);
    });
  });

  test("renders an editor-first lottery block as a composer node", async function (assert) {
    const markdown =
      '[choujiang name="Summer Giveaway" prize="Gift Card" winners="3" drawTime="2026-06-02 10:30" timeZone="Asia/Shanghai" minimumPoints="15" participationCost="5"]\nA long description for the draw.\n[/choujiang]\n';
    const expectedMarkdown =
      '[choujiang name="Summer Giveaway" prize="Gift Card" winners="3" drawTime="2026-06-02 10:30" timeZone="Asia/Shanghai" minimumPoints="15" participationCost="5" imageUrl=""]\nA long description for the draw.\n[/choujiang]\n\n';

    await testMarkdown(
      assert,
      markdown,
      () => {
        assert
          .dom(".composer-choujiang-node")
          .exists("Lottery node should be rendered");
        assert
          .dom(".composer-choujiang__name-input")
          .hasValue("Summer Giveaway");
        assert.dom(".composer-choujiang__prize-input").hasValue("Gift Card");
        assert.dom(".composer-choujiang__winners-input").hasValue("3");
        assert
          .dom(".composer-choujiang__draw-time-input")
          .hasValue("2026-06-02 10:30");
      },
      expectedMarkdown
    );
  });

  test("inline field edits serialize back to the lottery block", async function (assert) {
    const [editor] = await setupRichEditor(
      assert,
      '[choujiang name="Original" prize="Old Prize" winners="2" drawTime="2026-06-02 10:30" timeZone="Asia/Shanghai" minimumPoints="0" participationCost="0"]\nDescription\n[/choujiang]\n'
    );

    await fillIn(".composer-choujiang__name-input", "Updated Lottery");
    await fillIn(".composer-choujiang__prize-input", "New Prize");
    await fillIn(".composer-choujiang__winners-input", "4");
    await triggerEvent(".composer-choujiang__winners-input", "change");
    await settled();

    assert.true(
      editor.value.includes('name="Updated Lottery"'),
      "edited name is serialized"
    );
    assert.true(
      editor.value.includes('prize="New Prize"'),
      "edited prize is serialized"
    );
    assert.true(
      editor.value.includes('winners="4"'),
      "edited winner count is serialized"
    );
  });

  test("winner count cannot serialize below one", async function (assert) {
    const [editor] = await setupRichEditor(
      assert,
      '[choujiang name="Guarded" prize="Prize" winners="2" drawTime="2026-06-02 10:30" timeZone="Asia/Shanghai" minimumPoints="0" participationCost="0"]\nDescription\n[/choujiang]\n'
    );

    await fillIn(".composer-choujiang__winners-input", "0");
    await triggerEvent(".composer-choujiang__winners-input", "change");
    await settled();

    assert.dom(".composer-choujiang__winners-input").hasValue("1");
    assert.true(
      editor.value.includes('winners="1"'),
      "invalid winner count is clamped before serialization"
    );
    assert.false(
      editor.value.includes('winners="0"'),
      "invalid winner count is not serialized"
    );
  });

  test("delete action removes only the lottery node", async function (assert) {
    const [editor] = await setupRichEditor(
      assert,
      'Before text\n\n[choujiang name="Delete Me" prize="Prize" winners="1" drawTime="2026-06-02 10:30" timeZone="Asia/Shanghai" minimumPoints="0" participationCost="0"]\nDescription\n[/choujiang]\n\nAfter text'
    );

    await click(".composer-choujiang__delete-button");
    await settled();

    assert.true(editor.value.includes("Before text"), "text before remains");
    assert.true(editor.value.includes("After text"), "text after remains");
    assert.false(
      editor.value.includes("[choujiang"),
      "lottery block is removed"
    );
  });
});
