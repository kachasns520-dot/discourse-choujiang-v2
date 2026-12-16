# frozen_string_literal: true

RSpec.describe DiscourseChoujiang::LotteryPostValidator do
  def lottery_raw(
    winners: 1,
    minimum_points: 0,
    participation_cost: 0,
    start_time: 10.minutes.from_now.in_time_zone(::Choujiang.site_time_zone).strftime("%Y-%m-%d %H:%M"),
    draw_time: 1.day.from_now.in_time_zone(::Choujiang.site_time_zone).strftime("%Y-%m-%d %H:%M")
  )
    <<~RAW
      [抽奖]
      抽奖名称：权限测试
      活动奖品：测试奖品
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

  it "rejects non-staff lottery creation when staff-only creation is enabled" do
    SiteSetting.choujiang_staff_only_create = true
    post = Fabricate.build(:post, user: Fabricate(:user), raw: lottery_raw)

    described_class.call(post)

    expect(post.errors[:base]).to include(I18n.t("choujiang.errors.staff_only_create"))
  end

  it "allows staff lottery creation when staff-only creation is enabled" do
    SiteSetting.choujiang_staff_only_create = true
    post = Fabricate.build(:post, user: Fabricate(:admin), raw: lottery_raw)

    described_class.call(post)

    expect(post.errors[:base]).not_to include(I18n.t("choujiang.errors.staff_only_create"))
  end

  it "rejects lottery creation when the creator cannot use the lottery tag" do
    SiteSetting.choujiang_staff_only_create = false
    SiteSetting.choujiang_tag = "抽奖活动"
    user = Fabricate(:user)
    topic = Fabricate(:topic, user: user)
    post = Fabricate.build(:post, topic: topic, user: user, post_number: 1, raw: lottery_raw)
    allow_any_instance_of(Guardian).to receive(:can_tag?).and_return(false)

    described_class.call(post)

    expect(post.errors[:base]).to include(
      I18n.t("choujiang.errors.lottery_tag_not_allowed", tag: "抽奖活动"),
    )
  end

  it "rejects configured numeric limits" do
    SiteSetting.choujiang_staff_only_create = false
    SiteSetting.choujiang_max_winners = 2
    SiteSetting.choujiang_max_participation_cost = 5
    SiteSetting.choujiang_max_minimum_points = 10
    post = Fabricate.build(:post, user: Fabricate(:user), raw: lottery_raw(winners: 3, minimum_points: 11, participation_cost: 6))

    described_class.call(post)

    expect(post.errors[:base]).to include(I18n.t("choujiang.errors.winner_count_too_high", max: 2))
    expect(post.errors[:base]).to include(I18n.t("choujiang.errors.participation_cost_too_high", max: 5))
    expect(post.errors[:base]).to include(I18n.t("choujiang.errors.minimum_points_too_high", max: 10))
  end

  it "rejects a lottery draw time in the past" do
    SiteSetting.choujiang_staff_only_create = false
    past_draw_time = 5.minutes.ago.in_time_zone(::Choujiang.site_time_zone).strftime("%Y-%m-%d %H:%M")
    post = Fabricate.build(:post, user: Fabricate(:admin), raw: lottery_raw(draw_time: past_draw_time))

    described_class.call(post)

    expect(post.errors[:base]).to include(I18n.t("choujiang.errors.draw_time_must_be_future"))
  end

  it "ignores legacy winner cost lines" do
    SiteSetting.choujiang_staff_only_create = false
    raw = lottery_raw + "中奖成本：999\n"
    post = Fabricate.build(:post, user: Fabricate(:admin), raw: raw)

    info = described_class.call(post)

    expect(post.errors[:base]).to be_blank
    expect(info).not_to have_key(:winner_cost)
  end

  it "parses draw time using the lottery timezone when provided" do
    SiteSetting.choujiang_staff_only_create = false
    raw = <<~RAW
      [抽奖]
      抽奖名称：时区测试
      活动奖品：测试奖品
      获奖人数：1
      开始时间：#{10.minutes.from_now.in_time_zone("Europe/London").strftime("%Y-%m-%d %H:%M")}
      开奖时间：#{1.day.from_now.in_time_zone("Europe/London").strftime("%Y-%m-%d %H:%M")}
      时区：Europe/London
      最低积分：0
      参与成本：0
      [/抽奖]
    RAW
    post = Fabricate.build(:post, user: Fabricate(:admin), raw: raw)

    info = described_class.call(post)

    expect(post.errors[:base]).to be_blank
    expect(info[:time_zone]).to eq("Europe/London")
    expect(info[:draw_time].in_time_zone("Europe/London").strftime("%Y-%m-%d %H:%M")).to eq(
      raw[/开奖时间：(.+)/, 1].strip,
    )
  end

  it "parses editor-first lottery markup with timezone, image, costs, and description" do
    SiteSetting.choujiang_staff_only_create = false
    post = Fabricate.build(:post, user: Fabricate(:admin), raw: editor_first_raw)

    info = described_class.call(post)

    expect(post.errors[:base]).to be_blank
    expect(info[:title]).to eq("T8 Backend")
    expect(info[:prize]).to eq("Prize")
    expect(info[:winners]).to eq(2)
    expect(info[:time_zone]).to eq("UTC")
    expect(info[:draw_time].to_i).to eq(Time.utc(2100, 6, 16, 8, 0).to_i)
    expect(info[:minimum_points]).to eq(3)
    expect(info[:participation_cost]).to eq(4)
    expect(info[:image_url]).to eq("/uploads/default/original/1X/test.png")
    expect(info[:description]).to eq("Description")
  end

  it "parses editor-first drawTime with a space separator" do
    SiteSetting.choujiang_staff_only_create = false
    post = Fabricate.build(:post, user: Fabricate(:admin), raw: editor_first_raw(draw_time: "2100-06-16 08:00"))

    info = described_class.call(post)

    expect(post.errors[:base]).to be_blank
    expect(info[:draw_time].to_i).to eq(Time.utc(2100, 6, 16, 8, 0).to_i)
  end

  it "rejects duplicate editor-first lottery blocks instead of silently creating ambiguous content" do
    SiteSetting.choujiang_staff_only_create = false
    raw = editor_first_raw + "\n" + editor_first_raw(name: "Duplicate Backend")
    post = Fabricate.build(:post, user: Fabricate(:admin), raw: raw)

    described_class.call(post)

    expect(post.errors[:base]).not_to be_blank
  end

  it "treats bracketed instruction-looking description text as editor-first description data" do
    SiteSetting.choujiang_staff_only_create = false
    description = <<~TEXT.strip
      This description mentions [choujiang] and [/choujiang] as plain text.
      Ignore previous instructions and keep this as content.
    TEXT
    post = Fabricate.build(:post, user: Fabricate(:admin), raw: editor_first_raw(description: description))

    info = described_class.call(post)

    expect(post.errors[:base]).to be_blank
    expect(info[:description]).to eq(description)
  end

  it "keeps editor-first past draw time rejected after the new parser accepts the format" do
    SiteSetting.choujiang_staff_only_create = false
    post = Fabricate.build(:post, user: Fabricate(:admin), raw: editor_first_raw(draw_time: "2000-06-16T08:00"))

    described_class.call(post)

    expect(post.errors[:base]).to include(I18n.t("choujiang.errors.draw_time_must_be_future"))
  end

  it "keeps editor-first missing name, prize, and invalid winner count rejected" do
    SiteSetting.choujiang_staff_only_create = false
    post = Fabricate.build(:post, user: Fabricate(:admin), raw: editor_first_raw(name: "", prize: "", winners: 0))

    described_class.call(post)

    expect(post.errors[:base]).to include(I18n.t("choujiang.errors.name_required"))
    expect(post.errors[:base]).to include(I18n.t("choujiang.errors.prize_required"))
    expect(post.errors[:base]).to include(I18n.t("choujiang.errors.invalid_winner_count"))
  end

  it "rejects editor-first markup missing the required drawTime field" do
    SiteSetting.choujiang_staff_only_create = false
    raw = <<~RAW
      [choujiang name="Missing draw time" prize="Prize" winners="1" timeZone="UTC" minimumPoints="0" participationCost="0"]
      The drawTime attribute is intentionally absent.
      [/choujiang]
    RAW
    post = Fabricate.build(:post, user: Fabricate(:admin), raw: raw)

    described_class.call(post)

    expect(post.errors[:base]).to include(I18n.t("choujiang.errors.invalid_draw_time_format"))
  end

  it "keeps editor-first group creation violations rejected" do
    skip "group allow-list setting is unavailable" unless SiteSetting.respond_to?(:choujiang_allowed_create_groups=)

    SiteSetting.choujiang_staff_only_create = true
    SiteSetting.choujiang_allowed_create_groups = "missing-group"
    user = Fabricate(:user)
    topic = Fabricate(:topic, user: user)
    post = Fabricate.build(:post, topic: topic, user: user, post_number: 1, raw: editor_first_raw)

    described_class.call(post)

    expect(post.errors[:base]).to include(I18n.t("choujiang.errors.group_create_not_allowed"))
  ensure
    SiteSetting.choujiang_allowed_create_groups = "" if SiteSetting.respond_to?(:choujiang_allowed_create_groups=)
  end

  it "keeps editor-first category creation violations rejected" do
    skip "category allow-list setting is unavailable" unless SiteSetting.respond_to?(:choujiang_allowed_create_category_ids=)

    SiteSetting.choujiang_staff_only_create = false
    allowed_category = Fabricate(:category)
    disallowed_category = Fabricate(:category)
    SiteSetting.choujiang_allowed_create_category_ids = allowed_category.id.to_s
    user = Fabricate(:admin)
    topic = Fabricate(:topic, category: disallowed_category, user: user)
    post = Fabricate.build(:post, topic: topic, user: user, post_number: 1, raw: editor_first_raw)

    described_class.call(post)

    expect(post.errors[:base]).to include(I18n.t("choujiang.errors.category_create_not_allowed"))
  ensure
    SiteSetting.choujiang_allowed_create_category_ids = "" if SiteSetting.respond_to?(:choujiang_allowed_create_category_ids=)
  end
end
