cmake_minimum_required(VERSION 3.14)
project(exmind_updater LANGUAGES CXX)

if(POLICY CMP0091)
  cmake_policy(SET CMP0091 NEW)
endif()

# 仅在当前独立更新程序子目录内将 /MD 切换为静态链接 /MT，
# 确保复制到 %TEMP% 单独运行时零外部 VC++ 运行库依赖，且不影响主程序与插件。
foreach(_cfg "" "_DEBUG" "_RELEASE" "_PROFILE" "_RELWITHDEBINFO" "_MINSIZEREL")
  if(DEFINED CMAKE_CXX_FLAGS${_cfg})
    string(REPLACE "/MDd" "/MTd" CMAKE_CXX_FLAGS${_cfg} "${CMAKE_CXX_FLAGS${_cfg}}")
    string(REPLACE "/MD" "/MT" CMAKE_CXX_FLAGS${_cfg} "${CMAKE_CXX_FLAGS${_cfg}}")
  endif()
endforeach()

add_executable(exmind_updater WIN32
  "updater_main.cpp"
  "updater.rc"
  "updater.exe.manifest"
)

target_compile_features(exmind_updater PRIVATE cxx_std_17)
target_compile_options(exmind_updater PRIVATE /W4 /WX /wd4100 /EHsc /utf-8)
target_compile_definitions(exmind_updater PRIVATE
  "UNICODE"
  "_UNICODE"
  "NOMINMAX"
  "WIN32_LEAN_AND_MEAN"
  "FLUTTER_VERSION=\"${FLUTTER_VERSION}\""
  "FLUTTER_VERSION_MAJOR=${FLUTTER_VERSION_MAJOR}"
  "FLUTTER_VERSION_MINOR=${FLUTTER_VERSION_MINOR}"
  "FLUTTER_VERSION_PATCH=${FLUTTER_VERSION_PATCH}"
  "FLUTTER_VERSION_BUILD=${FLUTTER_VERSION_BUILD}"
)

# 静态链接 MSVC CRT：复制到 %TEMP% 运行时零外部 DLL 依赖，避免更新自身或缺少运行库
set_property(TARGET exmind_updater PROPERTY
  MSVC_RUNTIME_LIBRARY "MultiThreaded$<$<CONFIG:Debug>:Debug>"
)

target_link_libraries(exmind_updater PRIVATE
  "advapi32.lib"
  "shell32.lib"
  "user32.lib"
)
