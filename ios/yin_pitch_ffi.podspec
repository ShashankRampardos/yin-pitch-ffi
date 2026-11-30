Pod::Spec.new do |s|
  s.name             = 'yin_pitch_ffi'
  s.version          = '0.1.0'
  s.summary          = 'Ultra-low-latency C++ YIN pitch and snore detection engine via dart:ffi.'
  s.description      = <<-DESC
High-performance native C++ YIN pitch detection engine for Flutter via zero-copy dart:ffi.
                       DESC
  s.homepage         = 'https://github.com/ShashankRampardos/yin_pitch_ffi'
  s.license          = { :file => '../LICENSE' }
  s.author           = { 'Shashank Vashishtha' => 'shashank@example.com' }

  s.source           = { :path => '.' }
  s.source_files     = 'Classes/**/*'
  s.dependency 'Flutter'
  s.platform         = :ios, '13.0'

  s.pod_target_xcconfig = {
    'DEFINES_MODULE' => 'YES',
    'EXCLUDED_ARCHS[sdk=iphonesimulator*]' => 'i386',
    'CLANG_CXX_LANGUAGE_STANDARD' => 'c++17',
    'CLANG_CXX_LIBRARY' => 'libc++'
  }
  s.swift_version    = '5.0'
end