# frozen_string_literal: true

module DiscourseChoujiang
  class PointsController < ::ApplicationController
    requires_plugin DiscourseChoujiang::PLUGIN_NAME

    before_action :ensure_logged_in

    def show
      points = ::DiscourseChoujiang::GamificationPoints.user_points(current_user.id)

      render json: {
               success: true,
               user_id: current_user.id,
               username: current_user.username,
               points: points,
               gamification_score: points,
             }
    end
  end
end
