Pod::Spec.new do |s|
  s.name           = 'BayaanVariableBlur'
  s.version        = '1.0.0'
  s.summary        = 'A progressive blur with no tint, for content scrolling under a header'
  s.author         = 'Bayaan'
  s.homepage       = 'https://thebayaan.com'
  s.license        = 'MIT'
  s.platforms      = { :ios => '16.4' }
  s.source         = { git: '' }
  s.static_framework = true
  s.dependency 'ExpoModulesCore'
  s.source_files   = '**/*.swift'
end
