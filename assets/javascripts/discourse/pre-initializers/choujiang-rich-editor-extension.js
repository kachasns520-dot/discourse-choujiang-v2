import { camelize } from "@ember/string";
import { withPluginApi } from "discourse/lib/plugin-api";
import ChoujiangEditorNode from "../components/choujiang-editor-node.gjs";
import {
  normalizeLotteryData,
  serializeChoujiangBlock,
} from "../lib/choujiang-block.js";
import { cacheSiteSettings, siteSetting } from "../lib/choujiang-settings.js";

export const CHOUJIANG_ATTRIBUTES = {
  name: { default: "" },
  prize: { default: "" },
  winners: { default: "1" },
  startTime: { default: "" },
  drawTime: { default: "" },
  timeZone: { default: "Asia/Shanghai" },
  minimumPoints: { default: "0" },
  participationCost: { default: "0" },
  imageUrl: { default: null },
};

function dataAttrsFromDom(dom) {
  return Object.fromEntries(
    Object.entries(dom.dataset || {}).map(([key, value]) => [
      camelize(key),
      value,
    ])
  );
}

function textContentFor(node) {
  return node.textBetween(0, node.content.size, "\n", "\n");
}

function attrsFromToken(token) {
  return {
    ...(token.choujiangAttrs || {}),
    ...Object.fromEntries(
      (token.attrs || [])
        .filter(([key]) => key.startsWith("data-"))
        .map(([key, value]) => [camelize(key.slice(5)), value])
    ),
  };
}

export const choujiangRichEditorExtension = {
  nodeViews: {
    choujiangLottery: {
      component: ChoujiangEditorNode,
      hasContent: true,
    },
  },

  commands: ({ schema }) => ({
    insertChoujiangLottery:
      (data) =>
      (state, dispatch) => {
        const nodeType = schema.nodes.choujiangLottery;

        if (!nodeType) {
          return false;
        }

        const normalized = normalizeLotteryData(data);
        const attrs = {
          ...normalized,
          winners: String(normalized.winners),
          minimumPoints: String(normalized.minimumPoints),
          participationCost: String(normalized.participationCost),
        };
        const content = normalized.description
          ? schema.nodes.paragraph.create(
              null,
              schema.text(normalized.description)
            )
          : schema.nodes.paragraph.create();

        dispatch(
          state.tr
            .replaceSelectionWith(nodeType.create(attrs, content))
            .scrollIntoView()
        );

        return true;
      },
  }),

  nodeSpec: {
    choujiangLottery: {
      attrs: CHOUJIANG_ATTRIBUTES,
      group: "block",
      content: "block*",
      defining: true,
      isolating: true,
      selectable: true,
      parseDOM: [
        {
          tag: "div.composer-choujiang-node",
          getAttrs(dom) {
            return dataAttrsFromDom(dom);
          },
        },
      ],
      toDOM(node) {
        const element = document.createElement("div");
        element.classList.add("composer-choujiang-node");

        for (const [key, value] of Object.entries(node.attrs)) {
          if (value !== null && value !== undefined && value !== "") {
            element.dataset[key] = value;
          }
        }

        return element;
      },
    },
  },

  parse: {
    choujiang_open(state, token) {
      state.openNode(
        state.schema.nodes.choujiangLottery,
        normalizeLotteryData(attrsFromToken(token))
      );
    },

    choujiang_close(state) {
      if (state.top().type.name === "choujiangLottery") {
        state.closeNode();
      }
    },
  },

  serializeNode: {
    choujiangLottery(state, node) {
      state.write(
        `${serializeChoujiangBlock({
          ...node.attrs,
          description: textContentFor(node),
        })}\n\n`
      );
    },
  },

  inputRules: ({ utils: { convertFromMarkdown }, getContext }) => ({
    match: /^\[choujiang([^\]]*)]$/,
    handler: (state, match, start, end) => {
      const currentUser = getContext().currentUser;
      const timezone =
        currentUser?.user_option?.timezone ||
        siteSetting("choujiang_timezone") ||
        window.moment?.tz?.guess?.() ||
        "Asia/Shanghai";
      const attrs = match[1].trim();
      const defaultAttrs = `winners="1" timeZone="${timezone}" minimumPoints="0" participationCost="0"`;
      const markdown = attrs
        ? `[choujiang ${attrs}]\n[/choujiang]`
        : `[choujiang ${defaultAttrs}]\n[/choujiang]`;
      const doc = convertFromMarkdown(markdown);

      return doc.content.firstChild
        ? state.tr.replaceWith(start, end, doc.content.firstChild)
        : null;
    },
  }),
};

export default {
  initialize(container) {
    cacheSiteSettings(container.lookup("service:site-settings"));

    withPluginApi((api) => {
      api.registerRichEditorExtension(choujiangRichEditorExtension);
    });
  },
};
