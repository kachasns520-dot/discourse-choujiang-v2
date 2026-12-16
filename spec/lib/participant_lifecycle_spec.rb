# frozen_string_literal: true

RSpec.describe "Choujiang participant lifecycle" do
  def lottery_raw(
    title: "生命周期测试",
    prize: "测试奖品",
    winners: 1,
    start_time: 5.minutes.from_now.in_time_zone(::Choujiang.site_time_zone).strftime("%Y-%m-%d %H:%M"),
    draw_time: 10.minutes.from_now.in_time_zone(::Choujiang.site_time_zone).strftime("%Y-%m-%d %H:%M"),
    minimum_points: 0,
    participation_cost: 0
  )
    <<~RAW
      [抽奖]
      抽奖名称：#{title}
      活动奖品：#{prize}
      获奖人数：#{winners}
      开始时间：#{start_time}
      开奖时间：#{draw_time}
      最低积分：#{minimum_points}
      参与成本：#{participation_cost}
      [/抽奖]
    RAW
  end

  def editor_first_raw(
    name: "T8 Backend",
    prize: "Prize",
    winners: 2,
    start_time: "2100-06-15T08:00",
    draw_time: "2100-06-16T08:00",
    time_zone: "UTC",
    minimum_points: 3,
    participation_cost: 4,
    image_url: "/uploads/default/original/1X/test.png",
    description: "Description"
  )
    <<~RAW
      [choujiang name="#{name}" prize="#{prize}" winners="#{winners}" startTime="#{start_time}" drawTime="#{draw_time}" timeZone="#{time_zone}" minimumPoints="#{minimum_points}" participationCost="#{participation_cost}" imageUrl="#{image_url}"]
      #{description}
      [/choujiang]
    RAW
  end

  def create_record(topic:, post:, drawn: false, participation_cost: 0)
    ChoujiangRecord.create!(
      topic_id: topic.id,
      post_id: post.id,
      user_id: post.user_id,
      choujiang_title: "生命周期测试",
      choujiang_prize: "测试奖品",
      winner_count: 1,
      draw_time: 10.minutes.from_now,
      drawn: drawn,
      participation_cost: participation_cost,
    )
  end

  def tag_lottery_topic(topic)
    SiteSetting.choujiang_tag = "抽奖活动"
    tag = Tag.find_or_create_by!(name: SiteSetting.choujiang_tag)
    topic.tags << tag unless topic.tags.include?(tag)
    topic.save!
    topic.reload
  end

  def create_reply_without_auto_sync(topic:, user:)
    previous_enabled = SiteSetting.choujiang_enabled
    SiteSetting.choujiang_enabled = false
    Fabricate(:post, topic: topic, user: user, post_number: 2, raw: "参与抽奖测试回复")
  ensure
    SiteSetting.choujiang_enabled = previous_enabled
  end

  # 积分现在只存在装扮商店的钱包里，往钱包里充值即可
  def set_gamification_points(user, points)
    ::DiscourseChoujiang::GamificationPoints.award_points!(
      user.id,
      points,
      description: "spec seed",
      idempotency_key: "spec-seed:#{user.id}:#{SecureRandom.hex(6)}",
    )
  end

  it "auto-tags a new lottery post before creating its record" do
    SiteSetting.choujiang_enabled = true
    SiteSetting.choujiang_tag = "抽奖活动"
    Tag.find_or_create_by!(name: SiteSetting.choujiang_tag)
    user = Fabricate(:admin)
    topic = Fabricate(:topic, user: user)
    draw_time = 10.minutes.from_now.in_time_zone(::Choujiang.site_time_zone).strftime("%Y-%m-%d %H:%M")
    start_time = 5.minutes.from_now.in_time_zone(::Choujiang.site_time_zone).strftime("%Y-%m-%d %H:%M")
    raw = <<~RAW
      [抽奖]
      抽奖名称：自动标签测试
      活动奖品：测试奖品
      获奖人数：1
      开始时间：#{start_time}
      开奖时间：#{draw_time}
      最低积分：0
      参与成本：0
      [/抽奖]
    RAW

    post = Fabricate(:post, topic: topic, user: user, post_number: 1, raw: raw)

    expect(topic.reload.tags.pluck(:name)).to include("抽奖活动")
    expect(ChoujiangRecord.exists?(topic_id: topic.id, post_id: post.id)).to eq(true)
  end

  it "creates exactly one record for valid lottery content" do
    SiteSetting.choujiang_enabled = true
    SiteSetting.choujiang_staff_only_create = false
    SiteSetting.choujiang_creator_cost = 0
    SiteSetting.choujiang_tag = "抽奖活动"
    Tag.find_or_create_by!(name: SiteSetting.choujiang_tag)
    creator = Fabricate(:admin)
    topic = Fabricate(:topic, user: creator)

    post =
      Fabricate(
        :post,
        topic: topic,
        user: creator,
        post_number: 1,
        raw: lottery_raw(title: "单记录创建测试"),
      )

    records = ChoujiangRecord.where(topic_id: topic.id)
    expect(records.count).to eq(1)
    expect(records.first.post_id).to eq(post.id)
    expect(records.first.choujiang_title).to eq("单记录创建测试")
  end

  it "updates the same record when the first post lottery content changes" do
    SiteSetting.choujiang_enabled = true
    SiteSetting.choujiang_staff_only_create = false
    SiteSetting.choujiang_allow_edit = true
    SiteSetting.choujiang_edit_cost = 0
    SiteSetting.choujiang_creator_cost = 0
    SiteSetting.choujiang_tag = "抽奖活动"
    Tag.find_or_create_by!(name: SiteSetting.choujiang_tag)
    creator = Fabricate(:admin)
    topic = Fabricate(:topic, user: creator)
    post =
      Fabricate(
        :post,
        topic: topic,
        user: creator,
        post_number: 1,
        raw: lottery_raw(title: "编辑前测试"),
      )
    record = ChoujiangRecord.find_by!(topic_id: topic.id)
    edited_draw_time = 2.days.from_now.in_time_zone(::Choujiang.site_time_zone).strftime("%Y-%m-%d %H:%M")

    post.update!(raw: lottery_raw(title: "编辑后测试", draw_time: edited_draw_time))

    records = ChoujiangRecord.where(topic_id: topic.id)
    expect(records.count).to eq(1)
    expect(records.first.id).to eq(record.id)
    expect(records.first.choujiang_title).to eq("编辑后测试")
    expect(records.first.draw_time.to_i).to eq(::Choujiang.parse_draw_time_string(edited_draw_time).to_i)
  end

  it "creates exactly one record for editor-first lottery content" do
    SiteSetting.choujiang_enabled = true
    SiteSetting.choujiang_staff_only_create = false
    SiteSetting.choujiang_creator_cost = 0
    SiteSetting.choujiang_tag = "抽奖活动"
    Tag.find_or_create_by!(name: SiteSetting.choujiang_tag)
    creator = Fabricate(:admin)
    topic = Fabricate(:topic, user: creator)

    post =
      Fabricate(
        :post,
        topic: topic,
        user: creator,
        post_number: 1,
        raw: editor_first_raw,
      )

    records = ChoujiangRecord.where(topic_id: topic.id)
    expect(records.count).to eq(1)
    expect(records.first.post_id).to eq(post.id)
    expect(records.first.choujiang_title).to eq("T8 Backend")
    expect(records.first.choujiang_prize).to eq("Prize")
    expect(records.first.winner_count).to eq(2)
    expect(records.first.draw_time.to_i).to eq(Time.utc(2100, 6, 16, 8, 0).to_i)
    expect(records.first.participation_cost).to eq(4)
  end

  it "updates the same record when editor-first first-post content changes" do
    SiteSetting.choujiang_enabled = true
    SiteSetting.choujiang_staff_only_create = false
    SiteSetting.choujiang_allow_edit = true
    SiteSetting.choujiang_edit_cost = 0
    SiteSetting.choujiang_creator_cost = 0
    SiteSetting.choujiang_tag = "抽奖活动"
    Tag.find_or_create_by!(name: SiteSetting.choujiang_tag)
    creator = Fabricate(:admin)
    topic = Fabricate(:topic, user: creator)
    post =
      Fabricate(
        :post,
        topic: topic,
        user: creator,
        post_number: 1,
        raw: editor_first_raw(name: "Editor Before", draw_time: "2100-06-16T08:00"),
      )
    record = ChoujiangRecord.find_by!(topic_id: topic.id)

    post.update!(raw: editor_first_raw(name: "Editor After", draw_time: "2100-06-17 09:30"))

    records = ChoujiangRecord.where(topic_id: topic.id)
    expect(records.count).to eq(1)
    expect(records.first.id).to eq(record.id)
    expect(records.first.choujiang_title).to eq("Editor After")
    expect(records.first.draw_time.to_i).to eq(Time.utc(2100, 6, 17, 9, 30).to_i)
  end

  it "does not create duplicate records for duplicate editor-first blocks" do
    SiteSetting.choujiang_enabled = true
    SiteSetting.choujiang_staff_only_create = false
    SiteSetting.choujiang_creator_cost = 0
    SiteSetting.choujiang_tag = "抽奖活动"
    Tag.find_or_create_by!(name: SiteSetting.choujiang_tag)
    creator = Fabricate(:admin)
    topic = Fabricate(:topic, user: creator)
    raw = editor_first_raw + "\n" + editor_first_raw(name: "Duplicate Backend")

    post = Fabricate.build(:post, topic: topic, user: creator, post_number: 1, raw: raw)
    saved = post.save

    expect(saved).to eq(false)
    expect(ChoujiangRecord.where(topic_id: topic.id).count).to be <= 1
    expect(post.errors[:base]).not_to be_blank if ChoujiangRecord.where(topic_id: topic.id).empty?
  end

  it "blocks editing a drawn first-post lottery" do
    SiteSetting.choujiang_enabled = true
    SiteSetting.choujiang_staff_only_create = false
    SiteSetting.choujiang_allow_edit = true
    SiteSetting.choujiang_edit_cost = 0
    SiteSetting.choujiang_creator_cost = 0
    SiteSetting.choujiang_tag = "抽奖活动"
    Tag.find_or_create_by!(name: SiteSetting.choujiang_tag)
    creator = Fabricate(:admin)
    topic = Fabricate(:topic, user: creator)
    post =
      Fabricate(
        :post,
        topic: topic,
        user: creator,
        post_number: 1,
        raw: lottery_raw(title: "已开奖编辑测试"),
      )
    ChoujiangRecord.find_by!(topic_id: topic.id).update!(drawn: true, drawn_at: Time.current)

    saved = post.update(raw: lottery_raw(title: "不应保存的编辑"))

    expect(saved).to eq(false)
    expect(post.errors[:base]).to include(I18n.t("choujiang.errors.edit_not_allowed_after_draw"))
  end

  it "blocks editing a drawn editor-first first-post lottery" do
    SiteSetting.choujiang_enabled = true
    SiteSetting.choujiang_staff_only_create = false
    SiteSetting.choujiang_allow_edit = true
    SiteSetting.choujiang_edit_cost = 0
    SiteSetting.choujiang_creator_cost = 0
    SiteSetting.choujiang_tag = "抽奖活动"
    Tag.find_or_create_by!(name: SiteSetting.choujiang_tag)
    creator = Fabricate(:admin)
    topic = Fabricate(:topic, user: creator)
    post =
      Fabricate(
        :post,
        topic: topic,
        user: creator,
        post_number: 1,
        raw: editor_first_raw(name: "Drawn Editor Before"),
      )
    ChoujiangRecord.find_by!(topic_id: topic.id).update!(drawn: true, drawn_at: Time.current)

    saved = post.update(raw: editor_first_raw(name: "Drawn Editor After"))

    expect(saved).to eq(false)
    expect(post.errors[:base]).to include(I18n.t("choujiang.errors.edit_not_allowed_after_draw"))
  end

  it "deducts the configured edit cost when a lottery first post changes" do
    skip "discourse-user-cosmetics-store is not installed" if ::DiscourseChoujiang::GamificationPoints.wallet_service.blank?

    SiteSetting.choujiang_enabled = true
    SiteSetting.choujiang_staff_only_create = false
    SiteSetting.choujiang_allow_edit = true
    SiteSetting.choujiang_edit_cost = 7
    SiteSetting.choujiang_creator_cost = 0
    SiteSetting.choujiang_tag = "抽奖活动"
    Tag.find_or_create_by!(name: SiteSetting.choujiang_tag)
    creator = Fabricate(:admin)
    before_setup_points = ::DiscourseChoujiang::GamificationPoints.user_points(creator.id)
    if before_setup_points < 20
      ::DiscourseChoujiang::GamificationPoints.award_points!(
        creator.id,
        20 - before_setup_points,
        description: "Lottery edit cost test setup",
      )
    end
    topic = Fabricate(:topic, user: creator)
    post =
      Fabricate(
        :post,
        topic: topic,
        user: creator,
        post_number: 1,
        raw: lottery_raw(title: "编辑成本测试"),
      )
    before_edit_points = ::DiscourseChoujiang::GamificationPoints.user_points(creator.id)

    post.update!(raw: lottery_raw(title: "编辑成本已扣除"))

    expect(::DiscourseChoujiang::GamificationPoints.user_points(creator.id)).to eq(before_edit_points - 7)
  end

  it "charges creator cost only for the initial lottery record creation" do
    skip "discourse-user-cosmetics-store is not installed" if ::DiscourseChoujiang::GamificationPoints.wallet_service.blank?

    SiteSetting.choujiang_enabled = true
    SiteSetting.choujiang_staff_only_create = false
    SiteSetting.choujiang_allow_edit = true
    SiteSetting.choujiang_edit_cost = 0
    SiteSetting.choujiang_creator_cost = 9
    SiteSetting.choujiang_tag = "抽奖活动"
    Tag.find_or_create_by!(name: SiteSetting.choujiang_tag)
    creator = Fabricate(:admin)
    set_gamification_points(creator, 30)
    topic = Fabricate(:topic, user: creator)

    post =
      Fabricate(
        :post,
        topic: topic,
        user: creator,
        post_number: 1,
        raw: lottery_raw(title: "创建成本测试"),
      )

    record = ChoujiangRecord.find_by!(topic_id: topic.id)
    expect(ChoujiangRecord.where(topic_id: topic.id).count).to eq(1)
    expect(record.creator_cost).to eq(9)
    expect(::DiscourseChoujiang::GamificationPoints.user_points(creator.id)).to eq(21)

    post.update!(raw: lottery_raw(title: "创建成本编辑后测试"))

    records = ChoujiangRecord.where(topic_id: topic.id)
    expect(records.count).to eq(1)
    expect(records.first.id).to eq(record.id)
    expect(::DiscourseChoujiang::GamificationPoints.user_points(creator.id)).to eq(21)
  end

  it "keeps a participant and does not refund when the record is already drawn" do
    user = Fabricate(:user)
    topic = Fabricate(:topic, user: user)
    post = Fabricate(:post, topic: topic, user: user)
    record = create_record(topic: topic, post: post, drawn: true)
    participant =
      ChoujiangParticipant.create!(
        choujiang_record_id: record.id,
        user_id: user.id,
        post_id: post.id,
        cost_paid: 5,
      )

    expect(::DiscourseChoujiang::GamificationPoints).not_to receive(:award_points!)

    ::Choujiang.remove_participant(post)

    expect(ChoujiangParticipant.exists?(id: participant.id)).to eq(true)
  end

  it "refunds and removes a participant while the record is undrawn" do
    user = Fabricate(:user)
    topic = Fabricate(:topic, user: user)
    post = Fabricate(:post, topic: topic, user: user)
    record = create_record(topic: topic, post: post, drawn: false)
    participant =
      ChoujiangParticipant.create!(
        choujiang_record_id: record.id,
        user_id: user.id,
        post_id: post.id,
        cost_paid: 5,
      )

    expect(::DiscourseChoujiang::GamificationPoints).to receive(:award_points!).with(
      user.id,
      5,
      description: "Lottery entry refund",
      idempotency_key: match(/lottery-refund/),
    )

    ::Choujiang.remove_participant(post)

    expect(ChoujiangParticipant.exists?(id: participant.id)).to eq(false)
  end

  it "refunds participants and removes an undrawn record during cleanup" do
    user = Fabricate(:user)
    participant_user = Fabricate(:user)
    topic = Fabricate(:topic, user: user)
    post = Fabricate(:post, topic: topic, user: user)
    record = create_record(topic: topic, post: post, drawn: false)
    ChoujiangParticipant.create!(
      choujiang_record_id: record.id,
      user_id: participant_user.id,
      post_id: Fabricate(:post, topic: topic, user: participant_user).id,
      cost_paid: 3,
    )

    expect(::DiscourseChoujiang::GamificationPoints).to receive(:award_points!).with(
      participant_user.id,
      3,
      description: "Lottery cancellation refund",
      idempotency_key: match(/lottery-refund/),
    )

    ::Choujiang.cleanup_undrawn_record(topic.id)

    expect(ChoujiangRecord.exists?(id: record.id)).to eq(false)
    expect(ChoujiangParticipant.where(choujiang_record_id: record.id)).to be_blank
  end

  it "keeps a drawn record and its participants during cleanup" do
    user = Fabricate(:user)
    participant_user = Fabricate(:user)
    topic = Fabricate(:topic, user: user)
    post = Fabricate(:post, topic: topic, user: user)
    record = create_record(topic: topic, post: post, drawn: true)
    participant =
      ChoujiangParticipant.create!(
        choujiang_record_id: record.id,
        user_id: participant_user.id,
        post_id: Fabricate(:post, topic: topic, user: participant_user).id,
        cost_paid: 3,
      )

    expect(::DiscourseChoujiang::GamificationPoints).not_to receive(:award_points!)

    ::Choujiang.cleanup_undrawn_record(topic.id)

    expect(ChoujiangRecord.exists?(id: record.id)).to eq(true)
    expect(ChoujiangParticipant.exists?(id: participant.id)).to eq(true)
  end

  it "keeps participant evidence when a refund fails during removal" do
    user = Fabricate(:user)
    topic = Fabricate(:topic, user: user)
    post = Fabricate(:post, topic: topic, user: user)
    record = create_record(topic: topic, post: post, drawn: false)
    participant =
      ChoujiangParticipant.create!(
        choujiang_record_id: record.id,
        user_id: user.id,
        post_id: post.id,
        cost_paid: 5,
      )

    allow(::DiscourseChoujiang::GamificationPoints).to receive(:award_points!).and_raise(
      StandardError,
      "refund failed",
    )

    expect { ::Choujiang.remove_participant(post) }.to raise_error(StandardError, "refund failed")
    expect(ChoujiangParticipant.exists?(id: participant.id)).to eq(true)
  end

  it "keeps record evidence when a refund fails during cleanup" do
    user = Fabricate(:user)
    participant_user = Fabricate(:user)
    topic = Fabricate(:topic, user: user)
    post = Fabricate(:post, topic: topic, user: user)
    record = create_record(topic: topic, post: post, drawn: false)
    participant =
      ChoujiangParticipant.create!(
        choujiang_record_id: record.id,
        user_id: participant_user.id,
        post_id: Fabricate(:post, topic: topic, user: participant_user).id,
        cost_paid: 3,
      )

    allow(::DiscourseChoujiang::GamificationPoints).to receive(:award_points!).and_raise(
      StandardError,
      "refund failed",
    )

    expect { ::Choujiang.cleanup_undrawn_record(topic.id) }.to raise_error(StandardError, "refund failed")
    expect(ChoujiangRecord.exists?(id: record.id)).to eq(true)
    expect(ChoujiangParticipant.exists?(id: participant.id)).to eq(true)
  end

  it "cleans up an undrawn lottery when the first post is destroyed" do
    user = Fabricate(:user)
    participant_user = Fabricate(:user)
    topic = Fabricate(:topic, user: user)
    first_post = Fabricate(:post, topic: topic, user: user, post_number: 1)
    record = create_record(topic: topic, post: first_post, drawn: false)
    ChoujiangParticipant.create!(
      choujiang_record_id: record.id,
      user_id: participant_user.id,
      post_id: Fabricate(:post, topic: topic, user: participant_user).id,
      cost_paid: 4,
    )

    expect(::DiscourseChoujiang::GamificationPoints).to receive(:award_points!).with(
      participant_user.id,
      4,
      description: "Lottery cancellation refund",
      idempotency_key: match(/lottery-refund/),
    )

    ::Choujiang.handle_post_destroyed(first_post)

    expect(ChoujiangRecord.exists?(id: record.id)).to eq(false)
    expect(ChoujiangParticipant.where(choujiang_record_id: record.id)).to be_blank
  end

  it "keeps a drawn lottery when the first post is destroyed" do
    user = Fabricate(:user)
    participant_user = Fabricate(:user)
    topic = Fabricate(:topic, user: user)
    first_post = Fabricate(:post, topic: topic, user: user, post_number: 1)
    record = create_record(topic: topic, post: first_post, drawn: true)
    participant = ChoujiangParticipant.create!(
      choujiang_record_id: record.id,
      user_id: participant_user.id,
      post_id: Fabricate(:post, topic: topic, user: participant_user).id,
      cost_paid: 4,
    )

    expect(::DiscourseChoujiang::GamificationPoints).not_to receive(:award_points!)

    ::Choujiang.handle_post_destroyed(first_post)

    expect(ChoujiangRecord.exists?(id: record.id)).to eq(true)
    expect(ChoujiangParticipant.exists?(id: participant.id)).to eq(true)
  end

  it "does not remove or refund a participant when deletion races with a completed draw" do
    user = Fabricate(:user)
    participant_user = Fabricate(:user)
    topic = Fabricate(:topic, user: user)
    first_post = Fabricate(:post, topic: topic, user: user, post_number: 1)
    participant_post = Fabricate(:post, topic: topic, user: participant_user, post_number: 2)
    record = create_record(topic: topic, post: first_post, drawn: false)
    participant = ChoujiangParticipant.create!(
      choujiang_record_id: record.id,
      user_id: participant_user.id,
      post_id: participant_post.id,
      winner: 1,
      cost_paid: 4,
    )

    ChoujiangRecord.transaction do
      locked_record = ChoujiangRecord.lock.find(record.id)
      locked_record.update!(drawn: true, drawn_at: Time.current)
    end

    expect(::DiscourseChoujiang::GamificationPoints).not_to receive(:award_points!)

    ::Choujiang.remove_participant(participant_post)

    expect(ChoujiangParticipant.exists?(id: participant.id)).to eq(true)
    expect(participant.reload.winner).to eq(1)
  end

  it "returns nil when parsing a missing lottery post" do
    expect(::Choujiang.parse_choujiang_info(nil)).to eq(nil)
  end

  it "blocks saving a new lottery post when the draw time has already passed" do
    SiteSetting.choujiang_enabled = true
    SiteSetting.choujiang_staff_only_create = false
    user = Fabricate(:admin)
    topic = Fabricate(:topic, user: user)
    past_draw_time = 5.minutes.ago.in_time_zone(::Choujiang.site_time_zone).strftime("%Y-%m-%d %H:%M")
    start_time = 30.minutes.ago.in_time_zone(::Choujiang.site_time_zone).strftime("%Y-%m-%d %H:%M")
    raw = <<~RAW
      [抽奖]
      抽奖名称：过期时间入口测试
      活动奖品：测试奖品
      获奖人数：1
      开始时间：#{start_time}
      开奖时间：#{past_draw_time}
      最低积分：0
      参与成本：0
      [/抽奖]
    RAW
    post = Fabricate.build(:post, topic: topic, user: user, post_number: 1, raw: raw)

    expect { post.save! }.to raise_error(ActiveRecord::RecordInvalid)
    expect(post.errors[:base]).to include(I18n.t("choujiang.errors.draw_time_must_be_future"))
    expect(ChoujiangRecord.exists?(topic_id: topic.id)).to eq(false)
  end

  it "deducts the configured 50 point participation cost after a successful reply" do
    skip "discourse-user-cosmetics-store is not installed" if ::DiscourseChoujiang::GamificationPoints.wallet_service.blank?

    SiteSetting.choujiang_enabled = true
    creator = Fabricate(:user)
    participant_user = Fabricate(:user)
    topic = tag_lottery_topic(Fabricate(:topic, user: creator))
    first_post = Fabricate(:post, topic: topic, user: creator, post_number: 1)
    record = create_record(topic: topic, post: first_post, participation_cost: 50)
    participant_post = create_reply_without_auto_sync(topic: topic, user: participant_user)
    set_gamification_points(participant_user, 60)

    ::Choujiang.validate_participation!(participant_post)
    expect(participant_post.errors[:base]).to be_blank

    ::Choujiang.sync_participant(participant_post)

    participant = ChoujiangParticipant.find_by(choujiang_record_id: record.id, user_id: participant_user.id)
    expect(participant).to be_present
    expect(participant.cost_paid).to eq(50)
    expect(::DiscourseChoujiang::GamificationPoints.user_points(participant_user.id)).to eq(10)
  end

  it "deducts 50 points and records participation through the real reply creation hook" do
    skip "discourse-user-cosmetics-store is not installed" if ::DiscourseChoujiang::GamificationPoints.wallet_service.blank?

    SiteSetting.choujiang_enabled = true
    creator = Fabricate(:user)
    participant_user = Fabricate(:user)
    topic = tag_lottery_topic(Fabricate(:topic, user: creator))
    first_post = Fabricate(:post, topic: topic, user: creator, post_number: 1)
    record = create_record(topic: topic, post: first_post, participation_cost: 50)
    set_gamification_points(participant_user, 60)

    participant_post = PostCreator.create!(
      participant_user,
      topic_id: topic.id,
      raw: "参与抽奖真实入口测试",
    )

    participant = ChoujiangParticipant.find_by(choujiang_record_id: record.id, user_id: participant_user.id)
    expect(participant).to be_present
    expect(participant.post_id).to eq(participant_post.id)
    expect(participant.cost_paid).to eq(50)
    expect(::DiscourseChoujiang::GamificationPoints.user_points(participant_user.id)).to eq(10)
  end

  it "rejects and does not charge a reply when the user cannot afford the 50 point participation cost" do
    skip "discourse-user-cosmetics-store is not installed" if ::DiscourseChoujiang::GamificationPoints.wallet_service.blank?

    SiteSetting.choujiang_enabled = true
    creator = Fabricate(:user)
    participant_user = Fabricate(:user)
    topic = tag_lottery_topic(Fabricate(:topic, user: creator))
    first_post = Fabricate(:post, topic: topic, user: creator, post_number: 1)
    record = create_record(topic: topic, post: first_post, participation_cost: 50)
    participant_post = create_reply_without_auto_sync(topic: topic, user: participant_user)
    set_gamification_points(participant_user, 40)

    ::Choujiang.validate_participation!(participant_post)

    expect(participant_post.errors[:base]).to include(I18n.t("choujiang.errors.insufficient_balance", cost: 50))

    ::Choujiang.sync_participant(participant_post)

    expect(ChoujiangParticipant.exists?(choujiang_record_id: record.id, user_id: participant_user.id)).to eq(false)
    expect(::DiscourseChoujiang::GamificationPoints.user_points(participant_user.id)).to eq(40)
  end

  it "blocks the real reply creation path when the user cannot afford the 50 point participation cost" do
    skip "discourse-user-cosmetics-store is not installed" if ::DiscourseChoujiang::GamificationPoints.wallet_service.blank?

    SiteSetting.choujiang_enabled = true
    creator = Fabricate(:user)
    participant_user = Fabricate(:user)
    topic = tag_lottery_topic(Fabricate(:topic, user: creator))
    first_post = Fabricate(:post, topic: topic, user: creator, post_number: 1)
    record = create_record(topic: topic, post: first_post, participation_cost: 50)
    set_gamification_points(participant_user, 40)

    participant_post = PostCreator.create(
      participant_user,
      topic_id: topic.id,
      raw: "参与抽奖余额不足入口测试",
    )

    expect(participant_post).not_to be_persisted
    expect(participant_post.errors[:base]).to include(I18n.t("choujiang.errors.insufficient_balance", cost: 50))
    expect(ChoujiangParticipant.exists?(choujiang_record_id: record.id, user_id: participant_user.id)).to eq(false)
    expect(::DiscourseChoujiang::GamificationPoints.user_points(participant_user.id)).to eq(40)
  end
end
