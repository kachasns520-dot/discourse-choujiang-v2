import { module, test } from "qunit";
import {
  normalizeLotteryData,
  parseChoujiangBlock,
  replaceFirstChoujiangBlock,
  serializeChoujiangBlock,
} from "discourse/plugins/discourse-choujiang/discourse/lib/choujiang-block";

module("Unit | Choujiang | Lottery Block", function () {
  test("round trips an editor-first lottery block", function (assert) {
    const raw =
      '[choujiang name="Summer Giveaway" prize="Gift Card" winners="3" drawTime="2026-06-02 10:30" timeZone="Asia/Shanghai" minimumPoints="15" participationCost="5" imageUrl="https://example.com/image.png"]\nA long description for the draw.\n[/choujiang]';
    const siteSettings = {
      choujiang_max_winners: 10,
      choujiang_max_participation_cost: 50,
      choujiang_max_minimum_points: 100,
    };

    const parsed = parseChoujiangBlock(raw);
    const normalized = normalizeLotteryData(parsed, siteSettings);

    assert.strictEqual(normalized.name, "Summer Giveaway");
    assert.strictEqual(normalized.prize, "Gift Card");
    assert.strictEqual(normalized.winners, 3);
    assert.strictEqual(normalized.drawTime, "2026-06-02 10:30");
    assert.strictEqual(normalized.timeZone, "Asia/Shanghai");
    assert.strictEqual(normalized.minimumPoints, 15);
    assert.strictEqual(normalized.participationCost, 5);
    assert.strictEqual(
      normalized.description,
      "A long description for the draw.",
    );
    assert.strictEqual(normalized.imageUrl, "https://example.com/image.png");

    const serialized = serializeChoujiangBlock(normalized);
    assert.strictEqual(
      serialized,
      '[choujiang name="Summer Giveaway" prize="Gift Card" winners="3" drawTime="2026-06-02 10:30" timeZone="Asia/Shanghai" minimumPoints="15" participationCost="5" imageUrl="https://example.com/image.png"]\nA long description for the draw.\n[/choujiang]',
    );
  });

  test("applies defaults for optional fields", function (assert) {
    const raw =
      '[choujiang name="No Extras" prize="Sticker" winners="2" drawTime="2026-06-02 11:00" unknown="ignored"]\n[/choujiang]';

    const parsed = parseChoujiangBlock(raw);
    const normalized = normalizeLotteryData(parsed, {
      choujiang_max_winners: 8,
      choujiang_max_participation_cost: 100,
      choujiang_max_minimum_points: 1000,
      choujiang_timezone: "UTC",
    });

    assert.strictEqual(parsed.name, "No Extras");
    assert.strictEqual(parsed.prize, "Sticker");
    assert.strictEqual(parsed.winners, 2);
    assert.strictEqual(normalized.minimumPoints, 0);
    assert.strictEqual(normalized.participationCost, 0);
    assert.strictEqual(normalized.description, "");
    assert.strictEqual(normalized.imageUrl, null);
    assert.strictEqual(normalized.timeZone, "UTC");
  });

  test("returns null for malformed missing closing tag", function (assert) {
    const raw =
      '[choujiang name="Broken" prize="Oops" winners="1" drawTime="2026-06-02 12:00"]\nThis block is incomplete';

    assert.strictEqual(parseChoujiangBlock(raw), null);
  });

  test("sanitizes lottery markers in description fields", function (assert) {
    const raw =
      '[choujiang name="tricky" prize="safe" winners="1" drawTime="2026-06-02 13:00" minimumPoints="0" participationCost="0"]\nPayload with [choujiang name="nested"] and [/choujiang] markers.\n[/choujiang]';
    const parsed = parseChoujiangBlock(raw);
    const normalized = normalizeLotteryData(parsed, {
      choujiang_max_winners: 5,
      choujiang_max_participation_cost: 100,
      choujiang_max_minimum_points: 100,
      choujiang_timezone: "Asia/Shanghai",
    });

    const serialized = serializeChoujiangBlock(normalized);

    assert.strictEqual(
      (serialized.match(/\[choujiang\b/g) || []).length,
      1,
      "contains one opening lottery tag",
    );
    assert.strictEqual(
      (serialized.match(/\[\/choujiang\]/g) || []).length,
      1,
      "contains one closing lottery tag",
    );
    assert.false(
      serialized.includes('[choujiang name="nested"]'),
      "does not emit nested opening marker payload",
    );
    assert.true(
      serialized.includes("[/ choujiang]"),
      "escapes nested closing marker payload in description",
    );
  });

  test("replaces only the first valid lottery block in raw composer text", function (assert) {
    const first =
      '[choujiang name="First" prize="Old prize" winners="1" drawTime="2026-06-02 13:00" timeZone="UTC" minimumPoints="0" participationCost="0"]\nFirst description\n[/choujiang]';
    const second =
      '[choujiang name="Second" prize="Keep prize" winners="1" drawTime="2026-06-03 13:00" timeZone="UTC" minimumPoints="0" participationCost="0"]\nSecond description\n[/choujiang]';
    const replacement = serializeChoujiangBlock({
      name: "First",
      prize: "Updated prize",
      winners: 1,
      drawTime: "2026-06-02 13:00",
      timeZone: "UTC",
      minimumPoints: 0,
      participationCost: 0,
      description: "First description",
    });

    const updated = replaceFirstChoujiangBlock(
      `Before\n\n${first}\n\nBetween\n\n${second}\n\nAfter`,
      replacement,
    );

    assert.true(updated.includes("Before"), "preserves text before the block");
    assert.true(updated.includes("After"), "preserves text after the block");
    assert.true(
      updated.includes('prize="Updated prize"'),
      "replaces the first lottery block",
    );
    assert.false(
      updated.includes('prize="Old prize"'),
      "removes the old first block",
    );
    assert.true(
      updated.includes('name="Second" prize="Keep prize"'),
      "leaves duplicate later blocks unchanged",
    );
  });
});
