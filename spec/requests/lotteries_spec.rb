# frozen_string_literal: true

RSpec.describe "Discourse Choujiang lotteries" do
  before do
    SiteSetting.choujiang_enabled = true
    SiteSetting.choujiang_staff_only_create = false
    SiteSetting.choujiang_tag = "抽奖活动"
    Tag.find_or_create_by!(name: SiteSetting.choujiang_tag)
  end

  def editor_first_raw(
    name: "Chooser Lottery",
    prize: "Chooser Prize",
    winners: 2,
    start_time: "2100-06-15T08:00",
    draw_time: "2100-06-16T08:00",
    time_zone: "UTC",
    minimum_points: 3,
    participation_cost: 4,
    image_url: "/uploads/default/original/1X/test.png",
    description: "Chooser description"
  )
    <<~RAW.strip
      [choujiang name="#{name}" prize="#{prize}" winners="#{winners}" startTime="#{start_time}" drawTime="#{draw_time}" timeZone="#{time_zone}" minimumPoints="#{minimum_points}" participationCost="#{participation_cost}" imageUrl="#{image_url}"]
      #{description}
      [/choujiang]
    RAW
  end

  # 发帖时插件已经自动建过记录，这里按 topic 复用那一行，不要重复插入
  def create_record(topic:, post:)
    ChoujiangRecord.find_or_initialize_by(topic_id: topic.id).tap do |record|
      record.assign_attributes(
        post_id: post.id,
        user_id: post.user_id,
        choujiang_title: "Chooser Lottery",
        choujiang_prize: "Chooser Prize",
        winner_count: 2,
        draw_time: 10.minutes.from_now,
        drawn: false,
        participation_cost: 4,
        description: "Stored summary",
      )
      record.save!
    end
  end

  it "requires login for the chooser list" do
    get "/choujiang/lottery/list.json"

    expect(response.status).to eq(403)
  end

  it "returns visible lottery records for the editor chooser" do
    user = Fabricate(:user)
    sign_in(user)
    topic = Fabricate(:topic, user: user)
    topic.update!(tags: [Tag.find_or_create_by(name: SiteSetting.choujiang_tag)])
    post = Fabricate(:post, topic: topic, user: user, post_number: 1, raw: editor_first_raw)
    record = create_record(topic: topic, post: post)

    get "/choujiang/lottery/list.json"

    expect(response.status).to eq(200)
    expect(response.parsed_body["success"]).to eq(true)
    expect(response.parsed_body["lotteries"].first["id"]).to eq(record.id)
    expect(response.parsed_body["lotteries"].first["topic_id"]).to eq(topic.id)
    expect(response.parsed_body["lotteries"].first["title"]).to eq("Chooser Lottery")
  end

  it "returns details for a visible lottery topic" do
    user = Fabricate(:user)
    sign_in(user)
    topic = Fabricate(:topic, user: user)
    topic.update!(tags: [Tag.find_or_create_by(name: SiteSetting.choujiang_tag)])
    post = Fabricate(:post, topic: topic, user: user, post_number: 1, raw: editor_first_raw)
    create_record(topic: topic, post: post)

    get "/choujiang/lottery/details.json", params: { topic_id: topic.id }

    expect(response.status).to eq(200)
    expect(response.parsed_body["lottery"]["name"]).to eq("Chooser Lottery")
    expect(response.parsed_body["lottery"]["description"]).to eq("Chooser description")
    expect(response.parsed_body["lottery"]["time_zone"]).to eq("UTC")
    expect(response.parsed_body["lottery"]["minimum_points"]).to eq(3)
    expect(response.parsed_body["lottery"]["participation_cost"]).to eq(4)
    expect(response.parsed_body["lottery"]["image_url"]).to eq("/uploads/default/original/1X/test.png")
  end

  it "returns not found for malformed chooser detail ids" do
    sign_in(Fabricate(:user))

    get "/choujiang/lottery/details.json", params: { topic_id: "not-a-topic-id" }

    expect(response.status).to eq(404)
  end
end
