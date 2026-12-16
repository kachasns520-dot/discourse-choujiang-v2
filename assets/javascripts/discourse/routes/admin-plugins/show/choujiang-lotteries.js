import { service } from "@ember/service";
import { ajax } from "discourse/lib/ajax";
import DiscourseRoute from "discourse/routes/discourse";

export default class AdminPluginsShowChoujiangLotteries extends DiscourseRoute {
  @service currentUser;
  @service router;

  beforeModel() {
    if (!this.currentUser?.admin) {
      this.router.transitionTo("discovery.latest");
    }
  }

  async model() {
    const data = await ajax("/choujiang/admin/list.json");
    return { lotteries: data?.lotteries ?? [] };
  }
}
