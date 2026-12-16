# frozen_string_literal: true

# 抽奖的积分适配层现在只走装扮商店的钱包，这里测的是「适配层对钱包的用法」：
# 扣费能精确拒绝、退款幂等、商店缺失时安全降级。
RSpec.describe DiscourseChoujiang::GamificationPoints do
  fab!(:user) { Fabricate(:user) }

  before do
    skip "discourse-user-cosmetics-store is not installed" if described_class.wallet_service.blank?
    SiteSetting.discourse_cosmetics_store_enabled = true
  end

  def fund(amount)
    described_class.award_points!(
      user.id,
      amount,
      description: "spec seed",
      idempotency_key: "spec-seed:#{user.id}:#{SecureRandom.hex(6)}",
    )
  end

  it "reports the wallet balance as the user's points" do
    fund(120)

    expect(described_class.user_points(user.id)).to eq(120)
    expect(described_class.can_afford?(user.id, 100)).to eq(true)
  end

  it "refuses a debit larger than the balance and leaves the balance untouched" do
    fund(10)

    expect(described_class.deduct_points_exact(user.id, 5, description: "spec debit")).to eq(true)
    expect(described_class.user_points(user.id)).to eq(5)

    expect(described_class.deduct_points_exact(user.id, 6, description: "spec overdraft")).to eq(false)
    expect(described_class.user_points(user.id)).to eq(5)
  end

  it "does not debit twice for the same idempotency key" do
    fund(100)
    key = "spec-idempotent:#{user.id}"

    2.times do
      described_class.deduct_points_exact(user.id, 30, description: "spec double", idempotency_key: key)
    end

    expect(described_class.user_points(user.id)).to eq(70)
  end

  it "does not refund twice for the same idempotency key" do
    fund(100)
    charge_key = "spec-charge:#{user.id}"
    refund_key = "spec-refund:#{user.id}"

    described_class.deduct_points_exact(user.id, 40, description: "spec charge", idempotency_key: charge_key)
    2.times { described_class.award_points!(user.id, 40, description: "spec refund", idempotency_key: refund_key) }

    expect(described_class.user_points(user.id)).to eq(100)
  end

  it "keeps the wallet's lifetime counters honest after a refund" do
    fund(100)
    described_class.deduct_points_exact(user.id, 25, description: "spec charge", idempotency_key: "spec-life:#{user.id}")

    wallet = DiscourseCosmeticsStore::Wallet.find_by(user_id: user.id)
    expect(wallet.lifetime_spent).to eq(25)

    described_class.award_points!(
      user.id,
      25,
      description: "spec refund",
      idempotency_key: "spec-life-refund:#{user.id}",
    )

    wallet.reload
    expect(wallet.balance).to eq(100)
    expect(wallet.lifetime_spent).to eq(0)
  end
end
