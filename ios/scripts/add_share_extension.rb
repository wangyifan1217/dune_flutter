#!/usr/bin/env ruby
# frozen_string_literal: true

# 在 CI 打包期间通过 CocoaPods 自带的 xcodeproj gem 幂等地向 ios/Runner.xcodeproj
# 添加 ShareExtension App Extension Target，避免在 Windows 上手工编辑 pbxproj。

require 'xcodeproj'
require 'yaml'

project_path = File.expand_path('../Runner.xcodeproj', __dir__)
pubspec_path = File.expand_path('../../pubspec.yaml', __dir__)

team_id = ENV['IOS_TEAM_ID'] || 'U8443M3MV7'
profile_name = ENV['IOS_SHARE_EXT_PROFILE_NAME'] || 'Nova-Dunes-ShareExtension-AppStore'
ext_bundle_id = 'nova.dunes.dunes-app.ShareExtension'

pubspec = YAML.load_file(pubspec_path)
raw_version = (pubspec['version'] || '1.0.0+1').to_s
marketing_version, build_number = raw_version.split('+', 2)
build_number = '1' if build_number.nil? || build_number.empty?

project = Xcodeproj::Project.open(project_path)
runner_target = project.targets.find { |t| t.name == 'Runner' }
raise 'Runner target not found in Runner.xcodeproj' unless runner_target

ext_target = project.targets.find { |t| t.name == 'ShareExtension' }
if ext_target.nil?
  ext_target = project.new_target(:app_extension, 'ShareExtension', :ios, '15.0')

  ext_group = project.main_group.find_subpath('ShareExtension', true)
  ext_group.set_source_tree('<group>')
  ext_group.set_path('ShareExtension')

  swift_ref = ext_group.new_file('ShareViewController.swift')
  ext_group.new_file('Info.plist')
  ext_group.new_file('ShareExtension.entitlements')

  ext_target.source_build_phase.add_file_reference(swift_ref, true)

  runner_target.add_dependency(ext_target)

  embed_phase = runner_target.copy_files_build_phases.find { |p| p.name == 'Embed Foundation Extensions' }
  if embed_phase.nil?
    embed_phase = runner_target.new_copy_files_build_phase('Embed Foundation Extensions')
    embed_phase.dst_subfolder_spec = '13' # PlugIns
  end
  build_file = embed_phase.add_file_reference(ext_target.product_reference, true)
  build_file.settings = { 'ATTRIBUTES' => ['RemoveHeadersOnCopy', 'CodeSignOnCopy'] }
end

ext_target.build_configurations.each do |config|
  s = config.build_settings
  s['PRODUCT_NAME'] = '$(TARGET_NAME)'
  s['PRODUCT_BUNDLE_IDENTIFIER'] = ext_bundle_id
  s['INFOPLIST_FILE'] = 'ShareExtension/Info.plist'
  s['CODE_SIGN_ENTITLEMENTS'] = 'ShareExtension/ShareExtension.entitlements'
  s['IPHONEOS_DEPLOYMENT_TARGET'] = '15.0'
  s['SWIFT_VERSION'] = '5.0'
  s['TARGETED_DEVICE_FAMILY'] = '1,2'
  s['APPLICATION_EXTENSION_API_ONLY'] = 'YES'
  s['MARKETING_VERSION'] = marketing_version
  s['CURRENT_PROJECT_VERSION'] = build_number
  s['SKIP_INSTALL'] = 'YES'
  s['LD_RUNPATH_SEARCH_PATHS'] = ['$(inherited)', '@executable_path/Frameworks', '@executable_path/../../Frameworks']
  s['CODE_SIGN_STYLE'] = 'Manual'
  s['DEVELOPMENT_TEAM'] = team_id
  s['CODE_SIGN_IDENTITY[sdk=iphoneos*]'] = 'Apple Distribution'
  s['PROVISIONING_PROFILE_SPECIFIER'] = profile_name
end

project.save
puts "Configured ShareExtension target (bundle=#{ext_bundle_id}, version=#{marketing_version}+#{build_number}, profile=#{profile_name})"
