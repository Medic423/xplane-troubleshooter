cmake_minimum_required(VERSION 3.16)
project(XPLoadMonitor CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

# ---- Paths you might change ----
set(XPLANE_SDK_DIR "${CMAKE_CURRENT_SOURCE_DIR}/../SDK" CACHE PATH "X-Plane SDK folder")
set(XPLANE_ROOT    "D:/X-Plane 12"                     CACHE PATH "X-Plane 12 install folder")
option(COPY_TO_XPLANE "Copy win.xpl into X-Plane's plugins folder after each build" ON)
# --------------------------------

add_library(XPLoadMonitor SHARED src/XPLoadMonitor.cpp src/AirportIndex.cpp src/StallDetective.cpp)

target_include_directories(XPLoadMonitor PRIVATE "${XPLANE_SDK_DIR}/CHeaders/XPLM")
target_compile_definitions(XPLoadMonitor PRIVATE
    IBM=1 APL=0 LIN=0
    XPLM200=1 XPLM210=1 XPLM300=1 XPLM301=1 XPLM303=1
    XPLM400=1 XPLM410=1 XPLM420=1 XPLM430=1
    WIN32_LEAN_AND_MEAN NOMINMAX _CRT_SECURE_NO_WARNINGS)
target_link_libraries(XPLoadMonitor PRIVATE "${XPLANE_SDK_DIR}/Libraries/Win/XPLM_64.lib" psapi dxgi shell32)

# Static C++ runtime: other users won't need to install a Visual C++ redistributable.
set_property(TARGET XPLoadMonitor PROPERTY MSVC_RUNTIME_LIBRARY "MultiThreaded$<$<CONFIG:Debug>:Debug>")

# X-Plane expects the file to be named win.xpl
set_target_properties(XPLoadMonitor PROPERTIES PREFIX "" OUTPUT_NAME "win" SUFFIX ".xpl")

# Only copies when that folder exists, so a build on another PC simply skips this step.
if(COPY_TO_XPLANE AND EXISTS "${XPLANE_ROOT}/X-Plane.exe")
    set(PLUGIN_DEST "${XPLANE_ROOT}/Resources/plugins/XPLoadMonitor/64")
    add_custom_command(TARGET XPLoadMonitor POST_BUILD
        COMMAND ${CMAKE_COMMAND} -E make_directory "${PLUGIN_DEST}"
        COMMAND ${CMAKE_COMMAND} -E copy_if_different "$<TARGET_FILE:XPLoadMonitor>" "${PLUGIN_DEST}/win.xpl"
        COMMENT "Copying win.xpl to ${PLUGIN_DEST}")
endif()
