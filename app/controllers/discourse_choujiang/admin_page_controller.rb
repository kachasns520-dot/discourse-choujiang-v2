# frozen_string_literal: true

module DiscourseChoujiang
  # 抽奖管理后台页的 HTML 外壳。
  # 只负责让 Rails 接住 /admin/plugins/discourse-choujiang/lotteries，
  # 真正的内容由 Ember 路由 adminPlugins.show.choujiang-lotteries 渲染，
  # 数据走 /choujiang/admin/list.json 与 /choujiang/admin/draw.json。
  class AdminPageController < ::Admin::AdminController
    requires_plugin DiscourseChoujiang::PLUGIN_NAME

    def show
      respond_to do |format|
        format.html { render body: nil }
        format.json { render json: { success: true } }
      end
    end
  end
end
