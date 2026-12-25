cmake_minimum_required(VERSION 3.21)
project(padmap LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)
set(CMAKE_AUTORCC ON)
if(NOT CMAKE_BUILD_TYPE)
  set(CMAKE_BUILD_TYPE Release)
endif()

find_package(Qt6 REQUIRED COMPONENTS Core Gui Network Qml Quick QuickControls2 DBus)

# Everything but main.cpp, shared by the app and the tests, so each source
# compiles once and a new file in src/ needs no line here.
file(GLOB padmap_sources CONFIGURE_DEPENDS src/*.cpp src/*.h)
list(REMOVE_ITEM padmap_sources ${CMAKE_SOURCE_DIR}/src/main.cpp)
add_library(padmap_core STATIC ${padmap_sources})
target_include_directories(padmap_core PUBLIC src)
target_link_libraries(padmap_core PUBLIC
  Qt6::Core Qt6::Gui Qt6::Network Qt6::Qml Qt6::Quick Qt6::QuickControls2 Qt6::DBus)
target_compile_options(padmap_core PUBLIC -Wall -Wextra)

add_executable(padmap src/main.cpp src/resources.qrc)
target_link_libraries(padmap PRIVATE padmap_core)

option(BUILD_TESTING "Build the tests" ON)
if(BUILD_TESTING)
  find_package(Qt6 REQUIRED COMPONENTS Test)

  # The tests load the real Main.qml, so they carry the resources too.
  enable_testing()
  add_executable(padmap_tests tests/padmap_tests.cpp src/resources.qrc)
  target_link_libraries(padmap_tests PRIVATE padmap_core Qt6::Test)
  add_test(NAME padmap_tests COMMAND padmap_tests)
  add_test(NAME service_tests COMMAND /usr/bin/python3 -IB ${CMAKE_SOURCE_DIR}/tests/service_tests.py)
  add_test(NAME ctl_tests COMMAND /usr/bin/python3 -IB ${CMAKE_SOURCE_DIR}/tests/ctl_tests.py)
  set_tests_properties(padmap_tests PROPERTIES ENVIRONMENT QT_QPA_PLATFORM=offscreen)
endif()

# `cmake --install build --prefix ~/.local` puts the app in the launcher
# before it is packaged; a package installs the same files under /usr.
include(GNUInstallDirs)
install(TARGETS padmap RUNTIME DESTINATION ${CMAKE_INSTALL_BINDIR})
install(FILES share/padmap.desktop DESTINATION ${CMAKE_INSTALL_DATADIR}/applications)
install(FILES share/padmap.svg DESTINATION ${CMAKE_INSTALL_DATADIR}/icons/hicolor/scalable/apps)
install(FILES LICENSE DESTINATION ${CMAKE_INSTALL_DATADIR}/licenses/padmap)
