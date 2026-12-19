cmake_minimum_required(VERSION 3.21)

# Karchy.Files: the file explorer's native half (shell/plugins/files). A QML
# module the shell imports: folder listings read off the GUI thread, file
# operations with progress, the file clipboard, GIO mounts (network shares,
# phones) and thumbnails. Only Qt's public API and GIO, so a Qt 6 update
# doesn't need a rebuild.
project(karchy-files LANGUAGES C CXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)

find_package(Qt6 6.5 REQUIRED COMPONENTS Core Gui Qml Quick DBus)
find_package(PkgConfig REQUIRED)
pkg_check_modules(GIO REQUIRED IMPORTED_TARGET gio-2.0 gio-unix-2.0)
pkg_check_modules(ARCHIVE REQUIRED IMPORTED_TARGET libarchive)

qt_standard_project_setup(REQUIRES 6.5)

qt_add_qml_module(karchyfiles
  URI Karchy.Files
  VERSION 1.0
  PLUGIN_TARGET karchyfiles
  NO_GENERATE_PLUGIN_SOURCE
  NO_PLUGIN_OPTIONAL
  CLASS_NAME KarchyFilesPlugin
  OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/qml/Karchy/Files
  SOURCES
    src/plugin.cpp
    src/entry.h src/entry.cpp
    src/searchquery.h src/searchquery.cpp
    src/drive.h src/drive.cpp
    src/foldermodel.h src/foldermodel.cpp
    src/fileops.h src/fileops.cpp
    src/mounts.h src/mounts.cpp
    src/thumbnails.h src/thumbnails.cpp
    src/apps.h src/apps.cpp
    src/fileinfo.h src/fileinfo.cpp
    src/diskusage.h src/diskusage.cpp
    src/filemanagerbus.h src/filemanagerbus.cpp
    src/filepicker.h src/filepicker.cpp
    src/automount.h src/automount.cpp
)

# GLib's headers use `signals` as a name; Qt's keywords stay off.
target_compile_definitions(karchyfiles PRIVATE QT_NO_KEYWORDS)
target_include_directories(karchyfiles PRIVATE ${CMAKE_CURRENT_SOURCE_DIR}/src)
target_link_libraries(karchyfiles PRIVATE
  Qt6::Core Qt6::Gui Qt6::Qml Qt6::Quick Qt6::DBus PkgConfig::GIO PkgConfig::ARCHIVE)

# What the search box matches, on its own: tests/files-native.sh builds and
# runs it from a checkout. It isn't installed.
set(SEARCH_CHECK ${CMAKE_CURRENT_SOURCE_DIR}/../../tests/files-native/search-check.cpp)
if(EXISTS ${SEARCH_CHECK})
  add_executable(files-search-check EXCLUDE_FROM_ALL ${SEARCH_CHECK} src/searchquery.cpp)
  target_include_directories(files-search-check PRIVATE ${CMAKE_CURRENT_SOURCE_DIR}/src)
  target_link_libraries(files-search-check PRIVATE Qt6::Core)
endif()

include(GNUInstallDirs)
set(KARCHY_QML_DIR "${CMAKE_INSTALL_LIBDIR}/qt6/qml" CACHE STRING "Where QML modules are installed")
install(TARGETS karchyfiles LIBRARY DESTINATION ${KARCHY_QML_DIR}/Karchy/Files)
install(FILES
  ${CMAKE_BINARY_DIR}/qml/Karchy/Files/qmldir
  ${CMAKE_BINARY_DIR}/qml/Karchy/Files/karchyfiles.qmltypes
  DESTINATION ${KARCHY_QML_DIR}/Karchy/Files)

# karchy-file-chooser: the GTK 3 module that shows Files as GTK 3 apps' own
# Open and Save dialogs (D-209), loaded through GTK3_MODULES.
pkg_check_modules(GTK3 REQUIRED IMPORTED_TARGET gtk+-3.0 json-glib-1.0)
add_library(karchy-file-chooser MODULE gtk3/karchy-file-chooser.c)
set_target_properties(karchy-file-chooser PROPERTIES
  C_STANDARD 11 C_VISIBILITY_PRESET hidden
  LIBRARY_OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/gtk-3.0/modules)
target_compile_options(karchy-file-chooser PRIVATE -Wall -Wno-deprecated-declarations)
target_link_libraries(karchy-file-chooser PRIVATE PkgConfig::GTK3)
install(TARGETS karchy-file-chooser LIBRARY DESTINATION ${CMAKE_INSTALL_LIBDIR}/gtk-3.0/modules)

# karchy-message-dialog: the GTK 3 module that hands GTK 3 apps' message
# dialogs ("Save changes?") to the shell's prompt service (D-245), loaded
# through GTK3_MODULES beside karchy-file-chooser.
add_library(karchy-message-dialog MODULE gtk3/karchy-message-dialog.c)
set_target_properties(karchy-message-dialog PROPERTIES
  C_STANDARD 11 C_VISIBILITY_PRESET hidden
  LIBRARY_OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/gtk-3.0/modules)
target_compile_options(karchy-message-dialog PRIVATE -Wall -Wno-deprecated-declarations)
target_link_libraries(karchy-message-dialog PRIVATE PkgConfig::GTK3 PkgConfig::GIO)
install(TARGETS karchy-message-dialog LIBRARY DESTINATION ${CMAKE_INSTALL_LIBDIR}/gtk-3.0/modules)
