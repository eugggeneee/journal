#!/usr/bin/env ruby
# Called only for a generated iOS project whose checkout contains Journal widgets.
# CocoaPods supplies xcodeproj. When Flutter uses SPM, the runner can provision the
# same standard tool independently; we never install packages at runtime.
begin
  require 'xcodeproj'
rescue LoadError
  require 'rubygems'
  paths = Dir['/opt/homebrew/opt/cocoapods/libexec', '/usr/local/opt/cocoapods/libexec']
  Gem.use_paths(Gem.dir, (Gem.path + paths).uniq)
  require 'xcodeproj'
end

project_path = ARGV.fetch(0)
project = Xcodeproj::Project.open(project_path)
runner = project.targets.find { |target| target.name == 'Runner' }
abort 'Generated Xcode project has no Runner target' unless runner
group = project.main_group['JournalWidgets'] || project.main_group.new_group('JournalWidgets', 'JournalWidgets')
refs = %w[JournalWidgets.swift JournalWidgetBridge.swift JournalWidgetSnapshot.swift Widgets.xcconfig JournalWidgetGroups.entitlements WidgetInfo.plist].to_h do |name|
  [name, group.files.find { |ref| ref.path == name } || group.new_reference(name)]
end
widget = project.targets.find { |target| target.name == 'JournalWidgets' }
widget ||= project.new_target(:app_extension, 'JournalWidgets', :ios, '17.0', nil, :swift)
runner.add_dependency(widget) unless runner.dependencies.any? { |dep| dep.target == widget }

prefix = 'eugggeneee.journal'
configured_ids = runner.build_configurations.map { |c| c.build_settings['PRODUCT_BUNDLE_IDENTIFIER'] }
abort 'Unexpected Runner bundle identifier' unless configured_ids.all? { |value| value == prefix }
group_id = "group.#{prefix}"
entitlements = 'JournalWidgets/JournalWidgetGroups.entitlements'
runner.build_configurations.each do |config|
  settings = config.build_settings
  old = settings['CODE_SIGN_ENTITLEMENTS']
  abort "Existing unexpected Runner entitlements: #{old}" if old && old != entitlements
  settings['CODE_SIGN_ENTITLEMENTS'] = entitlements
  settings['JOURNAL_WIDGET_GROUP'] = group_id
end

runner.build_configurations.each do |config|
  kind = config.name == 'Debug' ? :debug : :release
  widget.add_build_configuration(config.name, kind)
end

widget.build_configurations.each do |config|
  config.base_configuration_reference = refs.fetch('Widgets.xcconfig')
  settings = config.build_settings
  settings.merge!(
    'PRODUCT_BUNDLE_IDENTIFIER' => "#{prefix}.widgets",
    'PRODUCT_NAME' => 'JournalWidgets',
    'APPLICATION_EXTENSION_API_ONLY' => 'YES',
    'CODE_SIGN_ENTITLEMENTS' => entitlements,
    'GENERATE_INFOPLIST_FILE' => 'NO',
    'INFOPLIST_FILE' => 'JournalWidgets/WidgetInfo.plist',
    'IPHONEOS_DEPLOYMENT_TARGET' => '17.0',
    'JOURNAL_WIDGET_GROUP' => group_id,
    'LD_RUNPATH_SEARCH_PATHS' => ['$(inherited)', '@executable_path/Frameworks', '@executable_path/../../Frameworks'],
    'SKIP_INSTALL' => 'YES',
    'SWIFT_VERSION' => '5.0',
    'TARGETED_DEVICE_FAMILY' => '1,2',
    'CLANG_ENABLE_MODULES' => 'YES'
  )
end

# Explicit source ownership: only the extension imports SwiftUI; only Runner imports Flutter.
{ runner => %w[JournalWidgetBridge.swift JournalWidgetSnapshot.swift],
  widget => %w[JournalWidgets.swift JournalWidgetSnapshot.swift] }.each do |target, names|
  names.each do |name|
    ref = refs.fetch(name)
    phase = target.source_build_phase
    phase.add_file_reference(ref, true)
  end
end

product = widget.product_reference
abort 'Generated widget has no .appex product' unless product && product.path.end_with?('.appex')
embed = runner.copy_files_build_phases.find { |phase| phase.name == 'Embed Journal Widgets' }
embed ||= runner.new_copy_files_build_phase('Embed Journal Widgets')
embed.dst_subfolder_spec = '13'
embed.dst_path = ''
embed.add_file_reference(product, true).settings = { 'ATTRIBUTES' => ['RemoveHeadersOnCopy'] }

# Flutter's assembly/embed scripts depend on Runner.app/Info.plist and traverse
# its contents. Copy .appex first to keep Xcode's build graph acyclic.
# https://docs.flutter.dev/platform-integration/ios/app-extensions
runner.build_phases.delete(embed)
flutter_script_index = runner.build_phases.find_index do |phase|
  phase.isa == 'PBXShellScriptBuildPhase' &&
    (phase.name == 'Thin Binary' || phase.shell_script.to_s.include?('xcode_backend.sh'))
end
abort 'Generated Flutter build phase is missing' unless flutter_script_index
runner.build_phases.insert(flutter_script_index, embed)

[runner, widget].each do |target|
  project.root_object.attributes['TargetAttributes'] ||= {}
  attributes = project.root_object.attributes['TargetAttributes'][target.uuid] ||= {}
  attributes['SystemCapabilities'] ||= {}
  attributes['SystemCapabilities']['com.apple.ApplicationGroups.iOS'] = { 'enabled' => 1 }
end
project.save
