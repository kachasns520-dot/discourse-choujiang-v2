import DBreadcrumbsItem from "discourse/ui-kit/d-breadcrumbs-item";
import DPageSubheader from "discourse/ui-kit/d-page-subheader";
import ChoujiangAdminLotteries from "discourse/plugins/discourse-choujiang/discourse/components/choujiang-admin-lotteries";

export default <template>
  <DBreadcrumbsItem
    @label="抽奖管理"
    @path="/admin/plugins/discourse-choujiang/lotteries"
  />

  <DPageSubheader
    @descriptionLabel="全部抽奖活动列表，可查看开奖状态、失败原因，并对未开奖的场次强制开奖。"
    @titleLabel="抽奖管理"
  />

  <div class="admin-detail choujiang-admin-page">
    <ChoujiangAdminLotteries @lotteries={{@model.lotteries}} />
  </div>
</template>
