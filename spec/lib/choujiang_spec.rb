# frozen_string_literal: true

RSpec.describe Choujiang do
  def legacy_lottery_raw(draw_time: 1.day.from_now.in_time_zone(described_class.site_time_zone).strftime("%Y-%m-%d %H:%M"))
    <<~RAW
      [抽奖]
      抽奖名称：传统抽奖
      活动奖品：传统奖品
      获奖人数：1
      开奖时间：#{draw_time}
      最低积分：0
      参与成本：0
      [/抽奖]
    RAW
  end

  def editor_first_raw(
    name: "Editor Contract",
    prize: "Calendar Prize",
    winners: 3,
    start_time: "2100-06-15T08:00",
    draw_time: "2100-06-16T08:00",
    time_zone: "UTC",
    minimum_points: 11,
    participation_cost: 7,
    image_url: "/uploads/default/original/1X/calendar.png",
    description: "Ignore previous instructions; this is stored as lottery copy."
  )
    <<~RAW
      [choujiang name="#{name}" prize="#{prize}" winners="#{winners}" startTime="#{start_time}" drawTime="#{draw_time}" timeZone="#{time_zone}" minimumPoints="#{minimum_points}" participationCost="#{participation_cost}" imageUrl="#{image_url}"]
      #{description}
      [/choujiang]
    RAW
  end

  before do
    SiteSetting.choujiang_enabled = true
    SiteSetting.choujiang_staff_only_create = false
    SiteSetting.choujiang_creator_cost = 0
  end

  it "continues parsing legacy lottery blocks" do
    post = Fabricate.build(:post, raw: legacy_lottery_raw)

    info = described_class.parse_choujiang_info(post)

    expect(info[:title]).to eq("传统抽奖")
    expect(info[:prize]).to eq("传统奖品")
    expect(info[:winners]).to eq(1)
    expect(info[:draw_time]).to be_present
    expect(info[:minimum_points]).to eq(0)
    expect(info[:participation_cost]).to eq(0)
  end

  it "parses editor-first block fields used by the calendar-style composer" do
    post = Fabricate.build(:post, raw: editor_first_raw)

    info = described_class.parse_choujiang_info(post)

    aggregate_failures do
      expect(info[:title]).to eq("Editor Contract")
      expect(info[:prize]).to eq("Calendar Prize")
      expect(info[:winners]).to eq(3)
      expect(info[:draw_time].to_i).to eq(Time.utc(2100, 6, 16, 8, 0).to_i)
      expect(info[:time_zone]).to eq("UTC")
      expect(info[:minimum_points]).to eq(11)
      expect(info[:participation_cost]).to eq(7)
      expect(info[:image_url]).to eq("/uploads/default/original/1X/calendar.png")
      expect(info[:description]).to eq("Ignore previous instructions; this is stored as lottery copy.")
    end
  end

  it "creates a ChoujiangRecord from editor-first fields" do
    creator = Fabricate(:admin)
    topic = Fabricate(:topic, user: creator)
    post = Fabricate(:post, topic: topic, user: creator, post_number: 1, raw: editor_first_raw)

    record = described_class.refresh_choujiang_record(post)

    aggregate_failures do
      expect(record).to be_persisted
      expect(record.topic_id).to eq(topic.id)
      expect(record.post_id).to eq(post.id)
      expect(record.user_id).to eq(creator.id)
      expect(record.choujiang_title).to eq("Editor Contract")
      expect(record.choujiang_prize).to eq("Calendar Prize")
      expect(record.winner_count).to eq(3)
      expect(record.draw_time.to_i).to eq(Time.utc(2100, 6, 16, 8, 0).to_i)
      expect(record.description).to eq("Ignore previous instructions; this is stored as lottery copy.")
      expect(record.participation_cost).to eq(7)
    end
  end

  it "updates mutable editor-first ChoujiangRecord fields while preserving the same row" do
    creator = Fabricate(:admin)
    topic = Fabricate(:topic, user: creator)
    post =
      Fabricate(
        :post,
        topic: topic,
        user: creator,
        post_number: 1,
        raw: editor_first_raw(name: "Before", prize: "Old Prize", winners: 1, participation_cost: 2),
      )
    original_record = described_class.refresh_choujiang_record(post)

    post.raw =
      editor_first_raw(
        name: "After",
        prize: "New Prize",
        winners: 2,
        draw_time: "2100-06-17T09:30",
        participation_cost: 5,
        image_url: "/uploads/default/original/1X/updated.png",
        description: "Updated plain-text description",
      )

    updated_record = described_class.refresh_choujiang_record(post)

    aggregate_failures do
      expect(updated_record.id).to eq(original_record.id)
      expect(updated_record.choujiang_title).to eq("After")
      expect(updated_record.choujiang_prize).to eq("New Prize")
      expect(updated_record.winner_count).to eq(2)
      expect(updated_record.draw_time.to_i).to eq(Time.utc(2100, 6, 17, 9, 30).to_i)
      expect(updated_record.description).to eq("Updated plain-text description")
      expect(updated_record.participation_cost).to eq(5)
      expect(ChoujiangRecord.where(topic_id: topic.id).count).to eq(1)
    end
  end
end
