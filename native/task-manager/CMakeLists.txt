cmake_minimum_required(VERSION 3.21)

# Karchy.TaskManager: the task manager's native half (shell/plugins/
# task-manager). A QML module: the sampler that reads the computer's units,
# processes and devices once a second on its own thread, the models the
# window shows them in, the graphs drawn on the scene graph, and the list of
# systemd services. Only Qt's public API, so a Qt 6 update doesn't need a
# rebuild; NVIDIA's libnvidia-ml is opened at run time when it is there.
project(karchy-task-manager LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)

find_package(Qt6 6.5 REQUIRED COMPONENTS Core Gui Qml Quick DBus)

qt_standard_project_setup(REQUIRES 6.5)

qt_add_qml_module(karchytaskmanager
  URI Karchy.TaskManager
  VERSION 1.0
  PLUGIN_TARGET karchytaskmanager
  NO_GENERATE_PLUGIN_SOURCE
  NO_PLUGIN_OPTIONAL
  CLASS_NAME KarchyTaskManagerPlugin
  OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/qml/Karchy/TaskManager
  SOURCES
    src/plugin.cpp
    src/files.h src/files.cpp
    src/bus.h src/bus.cpp
    src/snapshot.h
    src/desktopentries.h src/desktopentries.cpp
    src/nvml.h src/nvml.cpp
    src/reader.h src/reader.cpp
    src/keyedrows.h
    src/unitmodel.h src/unitmodel.cpp
    src/devicemodel.h src/devicemodel.cpp
    src/sampler.h src/sampler.cpp
    src/stroke.h
    src/graph.h src/graph.cpp
    src/servicelist.h src/servicelist.cpp
)

target_include_directories(karchytaskmanager PRIVATE ${CMAKE_CURRENT_SOURCE_DIR}/src)
target_compile_options(karchytaskmanager PRIVATE -Wall -Wextra -Wno-unused-parameter)
# libnvidia-ml is opened with dlopen, never linked: most computers have none.
target_link_libraries(karchytaskmanager PRIVATE
  Qt6::Core Qt6::Gui Qt6::Qml Qt6::Quick Qt6::DBus ${CMAKE_DL_LIBS})

include(GNUInstallDirs)
set(KARCHY_QML_DIR "${CMAKE_INSTALL_LIBDIR}/qt6/qml" CACHE STRING "Where QML modules are installed")
install(TARGETS karchytaskmanager LIBRARY DESTINATION ${KARCHY_QML_DIR}/Karchy/TaskManager)
install(FILES
  ${CMAKE_BINARY_DIR}/qml/Karchy/TaskManager/qmldir
  ${CMAKE_BINARY_DIR}/qml/Karchy/TaskManager/karchytaskmanager.qmltypes
  DESTINATION ${KARCHY_QML_DIR}/Karchy/TaskManager)
