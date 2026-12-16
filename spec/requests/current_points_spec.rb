# frozen_string_literal: true

RSpec.describe "Discourse Choujiang current points" do
  before { SiteSetting.choujiang_enabled = true }

  it "requires login" do
    get "/choujiang/current-points.json"

    expect(response.status).to eq(403)
  end

  it "returns the current user's gamification score" do
    user = Fabricate(:user)
    sign_in(user)

    if ActiveRecord::Base.connection.table_exists?(:gamification_scores)
      DB.exec(
        <<~SQL,
          INSERT INTO gamification_scores (user_id, date, score)
          VALUES (:user_id, :date, :score)
          ON CONFLICT (user_id, date)
          DO UPDATE SET score = EXCLUDED.score
        SQL
        user_id: user.id,
        date: Date.current,
        score: 17,
      )
    end

    get "/choujiang/current-points.json"

    expect(response.status).to eq(200)
    expect(response.parsed_body["success"]).to eq(true)
    expect(response.parsed_body["user_id"]).to eq(user.id)
    expect(response.parsed_body["points"]).to eq(
      ::DiscourseChoujiang::GamificationPoints.user_points(user.id),
    )
  end
end
