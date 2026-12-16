# frozen_string_literal: true

# 抽奖的积分（Orbs）适配层：只走装扮商店的钱包，不再直连 gamification 的表。
# 商店没装/被禁用时，付费抽奖自动失效（门槛按 0 处理、扣费直接失败），不会写坏任何数据。
module DiscourseChoujiang
  class GamificationPoints
    POINTS_CHANNEL_PREFIX = "/discourse-choujiang/points".freeze unless const_defined?(:POINTS_CHANNEL_PREFIX)

    class << self
      def wallet_service
        return @wallet_service if defined?(@wallet_service)
        @wallet_service =
          begin
            "DiscourseCosmeticsStore::WalletService".constantize
          rescue NameError
            nil
          end
      end

      # 钱包能用要同时满足两条：类被加载、且商店插件没被管理员关掉。
      # 只看类存在是不够的 —— 关掉商店后类还在内存里，会照常扣费。
      def available?
        return false if wallet_service.blank?
        return true unless SiteSetting.respond_to?(:discourse_cosmetics_store_enabled)

        SiteSetting.discourse_cosmetics_store_enabled
      end

      def user_points(user_id)
        return 0 if user_id.blank? || !available?

        user = ::User.find_by(id: user_id)
        return 0 if user.blank?

        wallet_service.fetch(user).balance.to_i
      rescue StandardError => e
        Rails.logger.warn("[discourse-choujiang] orbs balance lookup failed for user #{user_id}: #{e.class} #{e.message}")
        0
      end

      def can_afford?(user_id, points)
        required = points.to_i
        return true if required <= 0
        return false if user_id.blank? || !available?

        user_points(user_id) >= required
      end

      def user_points_map(user_ids)
        Array(user_ids).map(&:to_i).uniq.index_with { |id| user_points(id) }
      end

      # 精确扣费：余额不够就不扣，返回 false
      def deduct_points_exact(user_id, points, description: "抽奖扣费", idempotency_key: nil, reference: nil)
        required = points.to_i
        return true if required <= 0
        return false if user_id.blank? || !available?

        user = ::User.find_by(id: user_id)
        return false if user.blank?

        wallet_service.debit!(
          user: user,
          amount: required,
          entry_type: "purchase",
          idempotency_key: idempotency_key.presence || "lottery-entry:#{user_id}:#{SecureRandom.hex(8)}",
          reason: description,
          reference_type: reference && reference.class.name,
          reference_id: reference&.id,
        )
        publish_points_update(user_id, -required, description)
        true
      rescue StandardError => e
        Rails.logger.warn("[discourse-choujiang] orbs debit failed for user #{user_id}: #{e.class} #{e.message}")
        false
      end

      def deduct_points(user_id, points, description: "抽奖扣费", idempotency_key: nil)
        deduct_points_exact(user_id, points, description: description, idempotency_key: idempotency_key)
      end

      # 退款/返还：把 Orbs 还给用户。
      #
      # 商店没有提供「回滚一笔购买」的入口：它的 refund_debit! 是反向操作（退钱时收回
      # Orbs），recharge 走 credit! 但 entry_type=refund 只会从 lifetime_earned 里扣，
      # lifetime_spent 留着不动。所以钱先走商店的 credit! 记账，再把两个累计值修正回来，
      # 否则用户余额回来了、商店里却还显示这笔已经花掉了。
      def award_points!(user_id, points, description: "抽奖退款", idempotency_key: nil, reference: nil)
        amount = points.to_i
        return if amount <= 0 || user_id.blank? || !available?

        user = ::User.find_by(id: user_id)
        return if user.blank?

        key = idempotency_key.presence || "lottery-refund:#{user_id}:#{SecureRandom.hex(8)}"
        created = !::DiscourseCosmeticsStore::LedgerEntry.exists?(idempotency_key: key)

        wallet_service.credit!(
          user: user,
          amount: amount,
          entry_type: "refund",
          idempotency_key: key,
          reason: description,
          reference_type: reference && reference.class.name,
          reference_id: reference&.id,
        )

        correct_lifetime_counters(user, amount) if created
        publish_points_update(user_id, amount, description)
        true
      rescue StandardError => e
        Rails.logger.warn("[discourse-choujiang] orbs refund failed for user #{user_id}: #{e.class} #{e.message}")
        false
      end

      def award_points(user_id, points, description: "抽奖退款", idempotency_key: nil)
        award_points!(user_id, points, description: description, idempotency_key: idempotency_key)
      end

      private

      # credit! 的 refund 分支只回滚 lifetime_earned，不回滚 lifetime_spent。
      # 欠款状态下退还的 Orbs 会先抵扣欠款，累计值不好算，那种情况就不动它。
      def correct_lifetime_counters(user, amount)
        wallet = ::DiscourseCosmeticsStore::Wallet.find_by(user_id: user.id)
        return if wallet.blank? || wallet.debt.to_i.positive?

        wallet.update!(
          lifetime_earned: wallet.lifetime_earned.to_i + amount,
          lifetime_spent: [wallet.lifetime_spent.to_i - amount, 0].max,
        )
      rescue StandardError => e
        Rails.logger.warn("[discourse-choujiang] lifetime counter correction failed for user #{user.id}: #{e.class} #{e.message}")
      end

      def publish_points_update(user_id, delta, description)
        return if user_id.blank? || !defined?(MessageBus)

        current = user_points(user_id)
        DB.after_commit do
          MessageBus.publish(
            "#{POINTS_CHANNEL_PREFIX}/#{user_id.to_i}",
            {
              user_id: user_id.to_i,
              points: current,
              gamification_score: current,
              delta: delta.to_i,
              description: description.to_s,
            },
            user_ids: [user_id.to_i],
          )
        end
      rescue StandardError => e
        Rails.logger.warn("[discourse-choujiang] points publish failed: #{e.class} #{e.message}")
      end
    end
  end
end


