# frozen_string_literal: true

RSpec.describe "Discourse Choujiang participants" do
  before { SiteSetting.choujiang_enabled = true }

  def create_record(topic:, post:)
    ChoujiangRecord.create!(
      topic_id: topic.id,
      post_id: post.id,
      user_id: post.user_id,
      choujiang_title: "参与者展示测试",
      choujiang_prize: "测试奖品",
      winner_count: 1,
      draw_time: 10.minutes.from_now,
      drawn: false,
    )
  end

  it "returns visible participants for the topic" do
    creator = Fabricate(:user)
    participant_user = Fabricate(:user)
    topic = Fabricate(:topic, user: creator)
    post = Fabricate(:post, topic: topic, user: creator, post_number: 1)
    record = create_record(topic: topic, post: post)
    ChoujiangParticipant.create!(
      choujiang_record_id: record.id,
      user_id: participant_user.id,
      post_id: Fabricate(:post, topic: topic, user: participant_user).id,
      cost_paid: 0,
      winner: 1,
    )

    get "/choujiang/participants.json", params: { topic_id: topic.id }

    expect(response.status).to eq(200)
    expect(response.parsed_body["success"]).to eq(true)
    expect(response.parsed_body["participants_count"]).to eq(1)
    expect(response.parsed_body["participants"].first["username"]).to eq(participant_user.username)
    expect(response.parsed_body["participants"].first["avatar_template"]).to be_present
    expect(response.parsed_body["participants"].first["winner_rank"]).to eq(1)
  end

  it "caps the participant list when all participants are requested" do
    creator = Fabricate(:user)
    topic = Fabricate(:topic, user: creator)
    post = Fabricate(:post, topic: topic, user: creator, post_number: 1)
    record = create_record(topic: topic, post: post)

    130.times do
      user = Fabricate(:user)
      ChoujiangParticipant.create!(
        choujiang_record_id: record.id,
        user_id: user.id,
        post_id: Fabricate(:post, topic: topic, user: user).id,
        cost_paid: 0,
      )
    end

    get "/choujiang/participants.json", params: { topic_id: topic.id }
    expect(response.parsed_body["participants_count"]).to eq(130)
    expect(response.parsed_body["participants"].length).to eq(24)

    get "/choujiang/participants.json", params: { topic_id: topic.id, all: true }
    expect(response.parsed_body["participants_count"]).to eq(130)
    expect(response.parsed_body["participants"].length).to eq(100)
  end

  it "returns not found for a missing topic" do
    get "/choujiang/participants.json", params: { topic_id: 0 }

    expect(response.status).to eq(404)
  end
end
