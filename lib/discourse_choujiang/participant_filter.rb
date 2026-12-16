# frozen_string_literal: true

module DiscourseChoujiang
  module ParticipantFilter
    # 传入用户 ID 数组与积分门槛，返回满足门槛的用户 ID 数组
    def self.filter_by_points_at_least(user_ids, minimum_points)
      return Array(user_ids) if minimum_points.to_i <= 0

      ids = Array(user_ids).map(&:to_i).uniq
      points_by_user = DiscourseChoujiang::GamificationPoints.user_points_map(ids)

      ids.select do |uid|
        points_by_user.fetch(uid, 0) >= minimum_points.to_i
      end
    end

  end
end
