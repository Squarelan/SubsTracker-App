#!/usr/bin/env ruby
# frozen_string_literal: true

require 'xcodeproj'

bundle_id = ARGV[0].to_s.strip
app_group = ARGV[1].to_s.strip
marketing_version = ARGV[2].to_s.strip
build_number = ARGV[3].to_s.strip
bundle_id = 'dev.sqdevs.substracker' if bundle_id.empty?
app_group = 'group.dev.sqdevs.substracker' if app_group.empty?
widget_bundle_id = "#{bundle_id}.widget"

# 若未显式传入版本，从 pubspec.yaml 解析统一版本来源。
if marketing_version.empty? || build_number.empty?
  pubspec_path = File.expand_path('../../pubspec.yaml', __dir__)
  if File.exist?(pubspec_path)
    pubspec_ver = File.read(pubspec_path)[/^version:\s*([^\s#]+)/, 1]
    if pubspec_ver
      parts = pubspec_ver.split('+')
      marketing_version = parts[0].to_s if marketing_version.empty?
      build_number = parts[1].to_s if build_number.empty?
    end
  end
end
marketing_version = '1.0.0' if marketing_version.empty?
build_number = '1' if build_number.empty?

ios_dir = File.expand_path('..', __dir__)
project_path = File.join(ios_dir, 'Runner.xcodeproj')

# 1) 同步 App Group 到 Entitlements 与 Widget Swift
[
  File.join(ios_dir, 'Runner', 'Runner.entitlements'),
  File.join(ios_dir, 'SubsTrackerWidget', 'SubsTrackerWidget.entitlements')
].each do |path|
  next unless File.exist?(path)

  content = File.read(path)
  updated = content.gsub(
    %r{<key>com\.apple\.security\.application-groups</key>\s*<array>.*?</array>}m,
    "<key>com.apple.security.application-groups</key>\n\t<array>\n\t\t<string>#{app_group}</string>\n\t</array>"
  )
  File.write(path, updated) if updated != content
end

widget_swift_path = File.join(ios_dir, 'SubsTrackerWidget', 'SubsTrackerWidget.swift')
if File.exist?(widget_swift_path)
  swift = File.read(widget_swift_path)
  updated_swift = swift.gsub(
    /private let kAppGroupId = "[^"]+"/,
    %(private let kAppGroupId = "#{app_group}")
  )
  File.write(widget_swift_path, updated_swift) if updated_swift != swift
end

# 2) 配置 Xcode Project（幂等）
project = Xcodeproj::Project.open(project_path)
runner_target = project.targets.find { |t| t.name == 'Runner' }
raise 'Runner target not found in Runner.xcodeproj' unless runner_target

runner_target.build_configurations.each do |config|
  config.build_settings['PRODUCT_BUNDLE_IDENTIFIER'] = bundle_id
  config.build_settings['CODE_SIGN_ENTITLEMENTS'] = 'Runner/Runner.entitlements'
end

widget_target_name = 'SubsTrackerWidgetExtension'
widget_target = project.targets.find { |t| t.name == widget_target_name }

unless widget_target
  widget_target = project.new_target(:app_extension, widget_target_name, :ios, '16.0')
  puts "Created target #{widget_target_name}"
else
  puts "Target #{widget_target_name} already exists; updating settings"
end

widget_group = project.main_group.children.find { |c| c.display_name == 'SubsTrackerWidget' }
unless widget_group
  widget_group = project.main_group.new_group('SubsTrackerWidget', 'SubsTrackerWidget')
end

swift_file_ref = widget_group.files.find { |f| f.path == 'SubsTrackerWidget.swift' } ||
                 widget_group.new_file('SubsTrackerWidget.swift')
widget_group.files.find { |f| f.path == 'Info.plist' } ||
  widget_group.new_file('Info.plist')
widget_group.files.find { |f| f.path == 'SubsTrackerWidget.entitlements' } ||
  widget_group.new_file('SubsTrackerWidget.entitlements')

unless widget_target.source_build_phase.files_references.include?(swift_file_ref)
  widget_target.source_build_phase.add_file_reference(swift_file_ref)
end

# 确保与 Runner 一致拥有 Profile 构建配置
if runner_target.build_configurations.any? { |c| c.name == 'Profile' } &&
   widget_target.build_configurations.none? { |c| c.name == 'Profile' }
  release_cfg = widget_target.build_configurations.find { |c| c.name == 'Release' }
  profile_cfg = project.new(Xcodeproj::Project::Object::XCBuildConfiguration)
  profile_cfg.name = 'Profile'
  profile_cfg.build_settings = release_cfg ? Marshal.load(Marshal.dump(release_cfg.build_settings)) : {}
  widget_target.build_configuration_list.build_configurations << profile_cfg
end

widget_target.build_configurations.each do |config|
  bs = config.build_settings
  bs['PRODUCT_NAME'] = '$(TARGET_NAME)'
  bs['PRODUCT_BUNDLE_IDENTIFIER'] = widget_bundle_id
  bs['IPHONEOS_DEPLOYMENT_TARGET'] = '16.0'
  bs['SWIFT_VERSION'] = '5.0'
  bs['TARGETED_DEVICE_FAMILY'] = '1,2'
  bs['INFOPLIST_FILE'] = 'SubsTrackerWidget/Info.plist'
  bs['GENERATE_INFOPLIST_FILE'] = 'NO'
  bs['CODE_SIGN_ENTITLEMENTS'] = 'SubsTrackerWidget/SubsTrackerWidget.entitlements'
  bs['APPLICATION_EXTENSION_API_ONLY'] = 'YES'
  bs['SKIP_INSTALL'] = 'YES'
  bs['MARKETING_VERSION'] = marketing_version
  bs['CURRENT_PROJECT_VERSION'] = build_number
  bs['CODE_SIGN_STYLE'] = 'Automatic'
  bs['CLANG_ENABLE_MODULES'] = 'YES'
  bs['ALWAYS_EMBED_SWIFT_STANDARD_LIBRARIES'] = 'NO'
  bs['LD_RUNPATH_SEARCH_PATHS'] = [
    '$(inherited)',
    '@executable_path/Frameworks',
    '@executable_path/../../Frameworks'
  ]
end

# 确保 Runner 依赖并嵌入扩展
existing_dep = runner_target.dependencies.find { |d| d.target == widget_target }
runner_target.add_dependency(widget_target) unless existing_dep

embed_phase = runner_target.copy_files_build_phases.find do |p|
  p.name == 'Embed Foundation Extensions'
end
unless embed_phase
  embed_phase = runner_target.new_copy_files_build_phase('Embed Foundation Extensions')
  embed_phase.dst_subfolder_spec = '13' # PlugIns
end
embed_phase.dst_path = ''

product_ref = widget_target.product_reference
unless embed_phase.files_references.include?(product_ref)
  build_file = embed_phase.add_file_reference(product_ref)
  build_file.settings = { 'ATTRIBUTES' => ['RemoveHeadersOnCopy'] }
end

# 确保 Embed Foundation Extensions 位于 Thin Binary 之前，避免 Xcode Cycle inside Runner
embed_idx = runner_target.build_phases.index(embed_phase)
thin_idx = runner_target.build_phases.index { |p| p.respond_to?(:name) && p.name == 'Thin Binary' }
if embed_idx && thin_idx && embed_idx > thin_idx
  runner_target.build_phases.delete_at(embed_idx)
  runner_target.build_phases.insert(thin_idx, embed_phase)
  puts "Moved Embed Foundation Extensions before Thin Binary (index #{thin_idx})"
end

project.save
puts "Configured #{bundle_id} + #{widget_bundle_id} (App Group: #{app_group})"
