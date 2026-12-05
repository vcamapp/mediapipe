require 'xcodeproj'
require 'fileutils'
require_relative 'lib/versions'

root = File.expand_path('..', __dir__)
versions = read_versions(root)
project_dir = File.join(root, 'builder/mediapipe-tasks-vision-wrapper')
project_path = File.join(project_dir, 'MediaPipeTasksVisionCWrapper.xcodeproj')

# The framework has no sources of its own: the force-loaded static library is
# its implementation, and scripts/build.sh copies the public headers
# (source/Headers, a directory tree that a headers build phase would flatten)
# into the archived framework.
project = Xcodeproj::Project.new(project_path)

def configure_target(target, versions, infoplist)
  target.build_configurations.each do |config|
    config.build_settings['PRODUCT_BUNDLE_IDENTIFIER'] = 'com.vcamapp.mediapipe.tasks.vision.c'
    config.build_settings['PRODUCT_NAME'] = 'MediaPipeTasksVisionC'
    config.build_settings['MACH_O_TYPE'] = 'mh_dylib'
    config.build_settings['DEFINES_MODULE'] = 'YES'
    config.build_settings['SKIP_INSTALL'] = 'NO'
    config.build_settings['CODE_SIGNING_ALLOWED'] = 'NO'
    config.build_settings['CODE_SIGNING_REQUIRED'] = 'NO'
    config.build_settings['ARCHS'] = 'arm64'
    config.build_settings['MARKETING_VERSION'] = versions.fetch('PACKAGE_VERSION')
    config.build_settings['CURRENT_PROJECT_VERSION'] = versions.fetch('PACKAGE_BUILD')
    config.build_settings['VERSIONING_SYSTEM'] = 'apple-generic'
    config.build_settings['INFOPLIST_FILE'] = infoplist
    config.build_settings['MODULEMAP_FILE'] = '$(SRCROOT)/MediaPipeTasksVisionC/module.modulemap'
    config.build_settings['OTHER_LDFLAGS'] = '$(inherited) -lc++'
    # The graph library is force-loaded so calculator registrations survive;
    # exporting only the Mp* API lets dead stripping drop the rest of the
    # archive (LLM/text tooling, ICU, tracing) that vision never reaches.
    config.build_settings['EXPORTED_SYMBOLS_FILE'] = '$(SRCROOT)/MediaPipeTasksVisionC/ExportedSymbols.txt'
    config.build_settings['DEAD_CODE_STRIPPING'] = 'YES'
    config.build_settings['STRIP_INSTALLED_PRODUCT'] = 'YES'
    config.build_settings['STRIP_STYLE'] = 'non-global'
  end
end

def link_frameworks(project, target, names)
  names.each do |framework|
    file = project.frameworks_group.new_file("System/Library/Frameworks/#{framework}.framework")
    target.frameworks_build_phase.add_file_reference(file)
  end
end

# --- iOS target -------------------------------------------------------------
ios_target = project.new_target(:framework, 'MediaPipeTasksVisionC', :ios, versions.fetch('MINIMUM_IOS_VERSION'))
configure_target(ios_target, versions, 'MediaPipeTasksVisionC/Info.plist')
link_frameworks(project, ios_target, %w[AVFoundation Accelerate CoreGraphics CoreImage CoreMedia CoreVideo Foundation ImageIO Metal MetalKit OpenGLES QuartzCore Security UIKit])

# --- macOS target -----------------------------------------------------------
macos_target = project.new_target(:framework, 'MediaPipeTasksVisionCMac', :osx, versions.fetch('MINIMUM_MACOS_VERSION'))
configure_target(macos_target, versions, 'MediaPipeTasksVisionC/Info-macOS.plist')
# No UIKit / OpenGLES on macOS (scripts/build.sh adds Metal and OpenGL). AppKit
# is required by the statically linked OpenCV imgcodecs.
link_frameworks(project, macos_target, %w[AVFoundation Accelerate AppKit CoreGraphics CoreImage CoreMedia CoreVideo Foundation ImageIO QuartzCore Security])

project.save
