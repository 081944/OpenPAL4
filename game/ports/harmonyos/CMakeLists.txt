# HarmonyOS (OpenHarmony arm64-v8a) native player build.
# Invoked by entry/src/main/cpp/CMakeLists.txt with PAL4_ROOT pointing at game/.
cmake_minimum_required(VERSION 3.22)
project(pal4_harmonyos LANGUAGES C CXX)

set(PAL4_OHOS ON)
add_compile_definitions(PAL4_OHOS=1)
set(BUILD_TESTING OFF CACHE BOOL "" FORCE)
set(PAL4_VULKAN_PLAYER ON CACHE BOOL "" FORCE)
set(PAL4_VULKAN_SCENE ON CACHE BOOL "" FORCE)
set(PAL4_VULKAN_LIBRW ON CACHE BOOL "" FORCE)
set(PAL4_VULKAN_RMLUI ON CACHE BOOL "" FORCE)
set(PAL4_VULKAN_SDL ON CACHE BOOL "" FORCE)
set(PAL4_OPENAL_LOOPBACK_ONLY ON CACHE BOOL "" FORCE)

set(CMAKE_POSITION_INDEPENDENT_CODE ON)
set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS ON)
# OHOS NDK libc++ 15 lacks several C++20 <algorithm> ranges overloads.
set(CMAKE_CXX_FLAGS "${CMAKE_CXX_FLAGS} -Wno-unused-command-line-argument -I${PAL4_ROOT}/ports/harmonyos/compat -include ${PAL4_ROOT}/ports/harmonyos/ranges_compat.h")

set(PAL4_HARMONY_TP "${PAL4_ROOT}/ports/harmonyos/thirdparty/ohos-arm64-v8a")
if(PAL4_HARMONY_PREFIX MATCHES "/sdl2compat$")
    set(PAL4_SDL2_PREFIX "${PAL4_HARMONY_PREFIX}")
else()
    set(PAL4_SDL2_PREFIX "${PAL4_HARMONY_PREFIX}/sdl2compat")
endif()
set(SDL2_DIR "${PAL4_SDL2_PREFIX}/lib/cmake/SDL2" CACHE PATH "" FORCE)
find_package(SDL2 CONFIG REQUIRED)

add_library(SDL2::SDL2_mixer SHARED IMPORTED)
set_target_properties(SDL2::SDL2_mixer PROPERTIES
    IMPORTED_LOCATION "${PAL4_HARMONY_TP}/lib/libSDL2_mixer-2.0.so.0"
    INTERFACE_INCLUDE_DIRECTORIES "${PAL4_HARMONY_TP}/include/SDL2")

# Shared player pipeline (same as Android/Windows Vulkan ports).
add_subdirectory("${PAL4_ROOT}/render/vulkan" "${CMAKE_CURRENT_BINARY_DIR}/vulkan" EXCLUDE_FROM_ALL)
include("${PAL4_ROOT}/app/sdl/vulkan_player_platform.cmake")
pal4_add_vulkan_player_platform()
include("${PAL4_ROOT}/app/sdl/global_state.cmake")
include("${PAL4_ROOT}/app/sdl/vulkan_player.cmake")

# [PAL4_OHOS 路线] 内嵌 SPIR-V 运行时着色器：优先复制本地 generated_shaders/
# 预生成产物；缺失时（AUTO）自动调用 glslc + python3 生成，无需手动改参数。
# 可用 -DPAL4_OHOS_REGENERATE_SHADERS=OFF/ON/AUTO 覆盖，或
# -DPAL4_OHOS_GENERATED_SHADERS=<dir> 指定预生成头文件目录。
if(NOT DEFINED PAL4_OHOS_GENERATED_SHADERS)
    set(PAL4_OHOS_GENERATED_SHADERS "${CMAKE_CURRENT_LIST_DIR}/generated_shaders")
endif()
if(NOT DEFINED PAL4_OHOS_REGENERATE_SHADERS)
    set(PAL4_OHOS_REGENERATE_SHADERS AUTO)
endif()
set(PAL4_SHADER_HEADER "${CMAKE_CURRENT_BINARY_DIR}/ohos_shaders.h")
set(PAL4_HAVE_PREBUILT_SHADERS OFF)
if(EXISTS "${PAL4_OHOS_GENERATED_SHADERS}/ohos_shaders.h")
    set(PAL4_HAVE_PREBUILT_SHADERS ON)
endif()
if(NOT PAL4_HAVE_PREBUILT_SHADERS AND PAL4_OHOS_REGENERATE_SHADERS STREQUAL "OFF")
    message(FATAL_ERROR
        "Missing HarmonyOS shader header: ${PAL4_OHOS_GENERATED_SHADERS}/ohos_shaders.h\n"
        "Install glslc and python3, or pass -DPAL4_OHOS_REGENERATE_SHADERS=AUTO / ON "
        "(see game/ports/harmonyos/README.md).")
endif()
if(PAL4_OHOS_REGENERATE_SHADERS STREQUAL "ON" OR
   (PAL4_OHOS_REGENERATE_SHADERS STREQUAL "AUTO" AND NOT PAL4_HAVE_PREBUILT_SHADERS))
    find_program(PAL4_GLSLC NAMES glslc glslc.exe)
    find_package(Python3 COMPONENTS Interpreter QUIET)
    if(NOT PAL4_GLSLC OR NOT Python3_Interpreter_FOUND)
        message(FATAL_ERROR
            "HarmonyOS shaders are missing and glslc/python3 were not found.\n"
            "Install glslc (Vulkan SDK) and python3, or place ohos_shaders.h in "
            "${PAL4_OHOS_GENERATED_SHADERS} (see README.md).")
    endif()
    set(PAL4_SHADER_SRC "${PAL4_ROOT}/render/vulkan")
    set(PAL4_SHADER_BIN "${CMAKE_CURRENT_BINARY_DIR}/shaders")
    file(MAKE_DIRECTORY "${PAL4_SHADER_BIN}")
    set(PAL4_SHADER_NAMES
        atomic_basic.vert
        atomic_basic.frag
        combat_oldtv.frag
        scene_blur.frag
        scene_invert.frag)
    set(PAL4_SHADER_SPV "")
    foreach(name IN LISTS PAL4_SHADER_NAMES)
        set(spv "${PAL4_SHADER_BIN}/${name}.spv")
        add_custom_command(OUTPUT "${spv}"
            COMMAND "${PAL4_GLSLC}" --target-env=vulkan1.1
                -o "${spv}" "${PAL4_SHADER_SRC}/${name}"
            DEPENDS "${PAL4_SHADER_SRC}/${name}" VERBATIM)
        list(APPEND PAL4_SHADER_SPV "${spv}")
    endforeach()
    add_custom_command(OUTPUT "${PAL4_SHADER_HEADER}"
        COMMAND "${CMAKE_COMMAND}"
            "-DPYTHON=${Python3_EXECUTABLE}"
            "-DSHADER_DIR=${PAL4_SHADER_BIN}"
            "-DOUT=${PAL4_SHADER_HEADER}"
            -P "${CMAKE_CURRENT_SOURCE_DIR}/gen_shaders_header.cmake"
        DEPENDS ${PAL4_SHADER_SPV} "${CMAKE_CURRENT_SOURCE_DIR}/gen_shaders_header.cmake"
        VERBATIM)
else()
    if(NOT EXISTS "${PAL4_OHOS_GENERATED_SHADERS}/ohos_shaders.h")
        message(FATAL_ERROR "Missing pre-generated HarmonyOS shader header: ${PAL4_OHOS_GENERATED_SHADERS}/ohos_shaders.h")
    endif()
    add_custom_command(OUTPUT "${PAL4_SHADER_HEADER}"
        COMMAND "${CMAKE_COMMAND}" -E copy_if_different
            "${PAL4_OHOS_GENERATED_SHADERS}/ohos_shaders.h" "${PAL4_SHADER_HEADER}"
        DEPENDS "${PAL4_OHOS_GENERATED_SHADERS}/ohos_shaders.h" VERBATIM)
endif()

# OHOS has no native OpenAL output device. Feed 3D combat audio into SDL_mixer's
# postmix through AL_SOFT_loopback, exactly like the Switch port.
target_sources(pal4_chapter_combat_audio PRIVATE
    "${PAL4_ROOT}/media/audio/openal_mixer_bridge.cpp")
target_compile_definitions(pal4_chapter_combat_audio PRIVATE PAL4_COMBAT_SDL_MIXER_LOOPBACK=1)
target_include_directories(pal4_chapter_combat_audio PRIVATE "${PAL4_HARMONY_TP}/include/SDL2")
target_link_libraries(pal4_chapter_combat_audio PRIVATE SDL2::SDL2 SDL2::SDL2_mixer)
target_compile_options(OpenAL PRIVATE -ftls-model=local-exec)

add_library(main SHARED
    harmony_player_host.cpp
    ohos_sdl_vulkan_host.cpp
    "${PAL4_SHADER_HEADER}")
target_include_directories(main PRIVATE
    "${PAL4_ROOT}"
    "${PAL4_ROOT}/app/sdl"
    "${PAL4_ROOT}/tests/routes"
    "${CMAKE_CURRENT_BINARY_DIR}"
    "${PAL4_FFMPEG_ROOT}/include")
add_dependencies(main pal4-vulkan-atomic-shaders)
pal4_add_sdl_global_state(SDL2::SDL2)
pal4_add_sdl_vulkan_player(main)
target_compile_definitions(main PRIVATE
    PAL4_TEST_VERSION="harmonyos-vulkan"
    PAL4_OHOS=1
    VK_USE_PLATFORM_OHOS=1)
foreach(component avformat avcodec swscale swresample avutil)
    target_link_libraries(main PRIVATE "${PAL4_FFMPEG_ROOT}/lib/lib${component}.a")
endforeach()
target_link_libraries(main PRIVATE
    SDL2::SDL2_mixer
    hilog_ndk.z native_window z m
    "-Wl,-z,max-page-size=16384"
    "-Wl,--exclude-libs,ALL")
# DevEco CMake builds with -g; strip debug symbols from the shipped .so so the
# HAP stays ~50 MB instead of ~600 MB (dynamic exports for SDL_main are kept).
target_link_options(main PRIVATE "-Wl,-s")
