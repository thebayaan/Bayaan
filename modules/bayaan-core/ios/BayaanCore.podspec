require 'json'

package = JSON.parse(File.read(File.join(__dir__, '..', 'package.json')))

Pod::Spec.new do |s|
  s.name             = 'BayaanCore'
  s.version          = package['version']
  s.summary          = package['description']
  s.description      = package['description']
  s.license          = package['license']
  s.author           = 'Bayaan'
  s.homepage         = 'https://thebayaan.com'
  s.platforms        = { :ios => '16.4' }
  s.swift_version    = '5.9'
  s.source           = { :git => '' }
  s.static_framework = true

  s.dependency 'ExpoModulesCore'
  s.dependency 'onnxruntime-c', '1.24.3'

  s.source_files        = 'Sources/**/*.{h,m,mm,swift}'
  s.public_header_files = 'Sources/Headers/**/*.h'

  s.vendored_frameworks = [
    'Frameworks/BayaanCore.xcframework',
  ]

  s.resource_bundles = {
    'BayaanCoreData' => ['Resources/bayaan_core_data']
  }

  s.frameworks = [
    'Accelerate',
    'AVFoundation',
    'CoreGraphics',
    'CoreML',
    'CoreText',
    'Foundation',
    'UIKit',
  ]
  s.libraries = ['c++', 'sqlite3']

  s.pod_target_xcconfig = {
    'DEFINES_MODULE' => 'YES',
    'SWIFT_COMPILATION_MODE' => 'wholemodule',
    'CLANG_CXX_LANGUAGE_STANDARD' => 'c++17',
    'CLANG_CXX_LIBRARY' => 'libc++',
    'HEADER_SEARCH_PATHS' => '"$(PODS_TARGET_SRCROOT)/Sources/Headers"',
    'OTHER_LDFLAGS' => '-ObjC',
  }
end
