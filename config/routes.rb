# frozen_string_literal: true

DiscourseChoujiang::Engine.routes.draw do
  get "/current-points" => "points#show"
  get "/lottery/list" => "lotteries#index", as: :choujiang_lottery_list
  get "/lottery/details" => "lotteries#show", as: :choujiang_lottery_details
  get "/lottery/schedule" => "lotteries#schedule", as: :choujiang_lottery_schedule
  get "/participants" => "participants#index"
  get "/admin/list" => "admin#index"
  post "/admin/draw" => "admin#draw"
end
