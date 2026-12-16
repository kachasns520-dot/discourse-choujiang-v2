import { withPluginApi } from "discourse/lib/plugin-api";

const PLUGIN_ID = "discourse-choujiang";

export default {
  name: "choujiang-admin-plugin-configuration-nav",

  initialize(container) {
    const currentUser = container.lookup("service:current-user");
    if (!currentUser?.admin) {
      return;
    }

    withPluginApi((api) => {
      api.setAdminPluginIcon(PLUGIN_ID, "ticket");
      api.addAdminPluginConfigurationNav(PLUGIN_ID, [
        {
          text: "抽奖管理",
          route: "adminPlugins.show.choujiang-lotteries",
          description: "查看所有抽奖，强制开奖，排查失败原因",
        },
      ]);
    });
  },
};
