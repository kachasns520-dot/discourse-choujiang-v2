# frozen_string_literal: true

RSpec.describe DiscourseChoujiang::DrawExecutionService do
  before { SiteSetting.choujiang_enabled = true }

  def create_lottery_post(user:, topic:, draw_time:, title: "失败回滚测试")
    formatted_draw_time = draw_time.in_time_zone(::Choujiang.site_time_zone).strftime("%Y-%m-%d %H:%M")
    formatted_start_time = 2.minutes.from_now.in_time_zone(::Choujiang.site_time_zone).strftime("%Y-%m-%d %H:%M")
    raw = <<~RAW
      [抽奖]
      抽奖名称：#{title}
      活动奖品：测试奖品
      获奖人数：1
      开始时间：#{formatted_start_time}
      开奖时间：#{formatted_draw_time}
      最低积分：0
      参与成本：0
      简单说明：spec
      [/抽奖]
    RAW
    Fabricate(:post, topic: topic, user: user, post_number: 1, raw: raw)
  end

  it "does not mark the record drawn when result announcement fails" do
    user = Fabricate(:admin)
    topic = Fabricate(:topic, user: user)
    draw_time = 10.minutes.from_now
    post = create_lottery_post(user: user, topic: topic, draw_time: draw_time)
    topic.update!(highest_post_number: 1)

    record = ChoujiangRecord.find_or_initialize_by(topic_id: topic.id)
    record.update!(
      post_id: post.id,
      user_id: user.id,
      choujiang_title: "失败回滚测试",
      choujiang_prize: "测试奖品",
      winner_count: 1,
      draw_time: draw_time,
      drawn: false,
    )

    allow(::Choujiang).to receive(:select_winners).and_return([])
    allow(::Choujiang).to receive(:announce_winners).and_raise(StandardError, "announcement failed")

    expect {
      described_class.call(topic_id: topic.id, scheduled_time: draw_time.to_i)
    }.to raise_error(StandardError, "announcement failed")

    expect(record.reload.drawn).to eq(false)
    expect(post.reload.raw).not_to include("[抽奖结果]")
  end

  it "does not mark the record drawn when finalization fails" do
    user = Fabricate(:admin)
    topic = Fabricate(:topic, user: user)
    draw_time = 10.minutes.from_now
    post = create_lottery_post(user: user, topic: topic, draw_time: draw_time)
    topic.update!(highest_post_number: 1)

    record = ChoujiangRecord.find_or_initialize_by(topic_id: topic.id)
    record.update!(
      post_id: post.id,
      user_id: user.id,
      choujiang_title: "失败回滚测试",
      choujiang_prize: "测试奖品",
      winner_count: 1,
      draw_time: draw_time,
      drawn: false,
    )

    allow(::Choujiang).to receive(:select_winners).and_return([])
    allow(::Choujiang).to receive(:announce_winners)
    allow(::DiscourseChoujiang::DrawFinalizer).to receive(:call).and_raise(StandardError, "finalizer failed")

    expect {
      described_class.call(topic_id: topic.id, scheduled_time: draw_time.to_i)
    }.to raise_error(StandardError, "finalizer failed")

    expect(record.reload.drawn).to eq(false)
  end

  it "does not retry drawing when the failure threshold has been reached" do
    user = Fabricate(:admin)
    topic = Fabricate(:topic, user: user)
    draw_time = 10.minutes.from_now
    post = create_lottery_post(user: user, topic: topic, draw_time: draw_time, title: "失败阈值测试")
    topic.update!(highest_post_number: 1)

    record = ChoujiangRecord.find_or_initialize_by(topic_id: topic.id)
    record.update!(
      post_id: post.id,
      user_id: user.id,
      choujiang_title: "失败阈值测试",
      choujiang_prize: "测试奖品",
      winner_count: 1,
      draw_time: draw_time,
      drawn: false,
      failure_count: 3,
      failure_reason: "previous failure",
    )

    expect(::Choujiang).not_to receive(:select_winners)
    expect(::Choujiang).not_to receive(:announce_winners)

    described_class.call(topic_id: topic.id, scheduled_time: draw_time.to_i)

    expect(record.reload.drawn).to eq(false)
    expect(record.failure_count).to eq(3)
    expect(post.reload.raw).not_to include("[抽奖结果]")
  end
  it "draws winners without charging or rendering legacy winner cost" do
    creator = Fabricate(:admin)
    participant = Fabricate(:user)
    topic = Fabricate(:topic, user: creator)
    draw_time = 10.minutes.from_now
    formatted_draw_time = draw_time.in_time_zone(::Choujiang.site_time_zone).strftime("%Y-%m-%d %H:%M")
    formatted_start_time = 2.minutes.from_now.in_time_zone(::Choujiang.site_time_zone).strftime("%Y-%m-%d %H:%M")
    raw = <<~RAW
      [抽奖]
      抽奖名称：无中奖成本测试
      活动奖品：测试奖品
      获奖人数：1
      开始时间：#{formatted_start_time}
      开奖时间：#{formatted_draw_time}
      最低积分：0
      参与成本：0
      中奖成本：999
      简单说明：spec
      [/抽奖]
    RAW
    post = Fabricate(:post, topic: topic, user: creator, post_number: 1, raw: raw)
    participant_post = Fabricate(:post, topic: topic, user: participant, post_number: 2, raw: "join lottery")
    topic.update!(highest_post_number: 2)

    record = ChoujiangRecord.find_or_initialize_by(topic_id: topic.id)
    record.update!(
      post_id: post.id,
      user_id: creator.id,
      choujiang_title: "无中奖成本测试",
      choujiang_prize: "测试奖品",
      winner_count: 1,
      draw_time: draw_time,
      drawn: false,
    )
    ChoujiangParticipant.create!(
      choujiang_record_id: record.id,
      user_id: participant.id,
      post_id: participant_post.id,
      cost_paid: 0,
    )

    expect(::DiscourseChoujiang::GamificationPoints).not_to receive(:deduct_points_exact)

    described_class.call(topic_id: topic.id, scheduled_time: draw_time.to_i)

    expect(record.reload.drawn).to eq(true)
    expect(post.reload.raw).to include("[抽奖结果]")
    expect(post.raw).not_to include("
中奖成本")
    expect(participant_post.reload.raw).to include("won this lottery")
  end

end
