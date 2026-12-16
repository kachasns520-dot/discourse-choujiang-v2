# frozen_string_literal: true

require "yaml"

RSpec.describe "discourse-choujiang site settings" do
  def plugin_settings
    YAML.load_file(File.expand_path("../../config/settings.yml", __dir__))["discourse_choujiang"] || {}
  end

  def zh_site_settings
    YAML.load_file(File.expand_path("../../config/locales/server.zh_CN.yml", __dir__))["zh_CN"]["site_settings"] || {}
  end

  def en_site_settings
    YAML.load_file(File.expand_path("../../config/locales/server.en.yml", __dir__))["en"]["site_settings"] || {}
  end

  def plugin_source
    File.read(File.expand_path("../../plugin.rb", __dir__))
  end

  it "uses the latest native selector metadata for creator group and category settings" do
    expect(plugin_settings["choujiang_allowed_create_groups"]["type"]).to eq("group_list")
    expect(plugin_settings["choujiang_allowed_create_groups"]["area"]).to eq("group_permissions")
    expect(plugin_settings["choujiang_allowed_create_category_ids"]["type"]).to eq("category_list")
    expect(plugin_settings["choujiang_allowed_create_category_ids"]["list_type"]).to eq("compact")
  end

  it "has Chinese labels for every Choujiang admin setting" do
    [zh_site_settings].each do |settings_labels|
      plugin_settings.keys.each do |key|
        label = settings_labels[key]

        expect(label.to_s).not_to be_empty, "missing site_settings.#{key}"
        expect(label).to match(/\p{Han}/), "site_settings.#{key} should contain Chinese text"
        expect(label).not_to match(/Choujiang|lottery/i)
      end
    end
  end

  it "does not patch the global site setting label formatter" do
    # 设置名要翻译也不能改全站共用的 LabelFormatter，那是所有插件都在用的东西
    expect(plugin_source).not_to include("SiteSettings::LabelFormatter.singleton_class.prepend")
  end
end
