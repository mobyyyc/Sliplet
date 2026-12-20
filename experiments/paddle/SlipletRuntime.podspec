Pod::Spec.new do |s|
  s.name = 'SlipletRuntime'
  s.version = '1.24.3'
  s.summary = 'Local iOS evaluation dependencies'
  s.homepage = 'https://github.com/microsoft/onnxruntime'
  s.author = 'Sliplet'
  s.license = 'MIT and Apache-2.0'
  s.source = { :git => 'https://github.com/microsoft/onnxruntime.git', :tag => 'v1.24.3' }
  s.platform = :ios, '16.0'
  s.static_framework = true
  s.vendored_frameworks = 'onnxruntime.xcframework', 'build/opencv2.xcframework'
  s.source_files = 'ortsrc/objectivec/*.{h,mm}', 'ortsrc/objectivec/include/*.h'
  s.exclude_files = 'ortsrc/objectivec/*training*', 'ortsrc/objectivec/*checkpoint*', 'ortsrc/objectivec/include/*training*', 'ortsrc/objectivec/include/*checkpoint*'
  s.public_header_files = 'ortsrc/objectivec/include/*.h'
  s.compiler_flags = '-std=c++17', '-fobjc-arc-exceptions'
  s.libraries = 'c++', 'z'
  s.frameworks = 'Accelerate', 'CoreML', 'CoreVideo', 'AVFoundation', 'CoreMedia', 'CoreGraphics', 'ImageIO', 'AssetsLibrary'
  s.pod_target_xcconfig = { 'HEADER_SEARCH_PATHS' => '"${PODS_TARGET_SRCROOT}/ortsrc/objectivec" "${PODS_TARGET_SRCROOT}/onnxruntime.xcframework/ios-arm64/onnxruntime.framework/Headers"' }
end
