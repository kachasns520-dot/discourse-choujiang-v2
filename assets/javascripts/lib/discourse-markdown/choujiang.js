const DATA_PREFIX = "data-";

// 属性值直接进 HTML 属性：引号/& 由渲染器转义，这里把尖括号拿掉，
// 以免带 <script> 的名字原样出现在页面源码里（名字里这些字符没有意义）
function sanitizeAttributeValue(value) {
  return String(value).replace(/[<>]/g, "");
}
const ALLOWED_ATTRIBUTES = [
  "name",
  "prize",
  "winners",
  "startTime",
  "drawTime",
  "timeZone",
  "minimumPoints",
  "participationCost",
  "imageUrl",
];

const rule = {
  tag: "choujiang",

  before(state, { attrs }) {
    const token = state.push("choujiang_open", "div", 1);
    token.attrs = [["class", "composer-choujiang-node"]];
    token.choujiangAttrs = {};

    for (const key of ALLOWED_ATTRIBUTES) {
      if (attrs[key] !== undefined) {
        const value = String(attrs[key]);
        token.choujiangAttrs[key] = value;
        token.attrs.push([`${DATA_PREFIX}${key}`, sanitizeAttributeValue(value)]);
      }
    }
  },

  after(state, openToken) {
    if (openToken.type === "choujiang_open") {
      state.push("choujiang_close", "div", -1);
    }
  },
};

export function setup(helper) {
  helper.allowList(["div.composer-choujiang-node", "div[data-*]"]);
  helper.registerPlugin((md) => md.block.bbcode.ruler.push("choujiang", rule));
}
