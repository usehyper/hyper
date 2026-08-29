cmake_minimum_required(VERSION 3.24)

project(HyperShell VERSION 0.1.0 LANGUAGES C CXX)

include(GNUInstallDirs)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)

find_package(Qt6 6.8 REQUIRED COMPONENTS Core DBus Gui Network Qml Quick Test WaylandCompositor)
find_package(PkgConfig REQUIRED)
find_program(WAYLAND_SCANNER wayland-scanner REQUIRED)
pkg_check_modules(WLROOTS REQUIRED IMPORTED_TARGET
    wlroots-0.20
    wayland-server
    xkbcommon
    pixman-1
)
pkg_check_modules(LIBPULSE REQUIRED IMPORTED_TARGET libpulse)

qt_standard_project_setup(REQUIRES 6.8)

set(HYPER_GENERATED_PROTOCOL_DIR "${CMAKE_CURRENT_BINARY_DIR}/generated-protocols")
set(HYPER_OUTPUT_POWER_PROTOCOL_HEADER
    "${HYPER_GENERATED_PROTOCOL_DIR}/wlr-output-power-management-unstable-v1-protocol.h")
add_custom_command(
    OUTPUT "${HYPER_OUTPUT_POWER_PROTOCOL_HEADER}"
    COMMAND "${CMAKE_COMMAND}" -E make_directory "${HYPER_GENERATED_PROTOCOL_DIR}"
    COMMAND "${WAYLAND_SCANNER}" server-header
        "${CMAKE_CURRENT_SOURCE_DIR}/protocols/wlr-output-power-management-unstable-v1.xml"
        "${HYPER_OUTPUT_POWER_PROTOCOL_HEADER}"
    DEPENDS "${CMAKE_CURRENT_SOURCE_DIR}/protocols/wlr-output-power-management-unstable-v1.xml"
    VERBATIM
)
add_custom_target(hyper-protocol-headers
    DEPENDS "${HYPER_OUTPUT_POWER_PROTOCOL_HEADER}")

qt_add_executable(hyper-shell
    src/main.cpp
    src/applicationmanager.cpp
    src/applicationmanager.h
    src/crashguard.cpp
    src/crashguard.h
    src/compositorconnection.cpp
    src/compositorconnection.h
    src/systembroker.cpp
    src/systembroker.h
    src/notificationmanager.cpp
    src/notificationmanager.h
)

qt_add_qml_module(hyper-shell
    URI Hyper.Shell
    VERSION 1.0
    QML_FILES
        qml/Main.qml
        qml/ShellClient.qml
        qml/components/AppRail.qml
        qml/components/SystemBar.qml
        qml/components/NotificationCenter.qml
        qml/components/QuickSettings.qml
        qml/components/HyperButton.qml
        qml/components/HyperCheckBox.qml
        qml/components/SurfaceStage.qml
)

target_link_libraries(hyper-shell PRIVATE
    Qt6::Core
    Qt6::DBus
    Qt6::Gui
    Qt6::Network
    Qt6::Qml
    Qt6::Quick
    Qt6::WaylandCompositor
    PkgConfig::LIBPULSE
)

add_executable(hyper-compositor
    src/compositor/main.c
    src/compositor/input.c
	 src/compositor/dnd.c
    src/compositor/output.c
    src/compositor/xdg.c
	 src/compositor/xwayland.c
    src/compositor/decoration.c
    src/compositor/protocols.c
    src/compositor/text_input.c
	 src/compositor/session_lock.c
    src/compositor/ipc.c
    src/compositor/server.h
)
add_dependencies(hyper-compositor hyper-protocol-headers)
target_include_directories(hyper-compositor PRIVATE
    "${HYPER_GENERATED_PROTOCOL_DIR}")
set_target_properties(hyper-compositor PROPERTIES AUTOMOC OFF AUTOUIC OFF AUTORCC OFF)
target_compile_definitions(hyper-compositor PRIVATE WLR_USE_UNSTABLE)
target_compile_options(hyper-compositor PRIVATE -Wall -Wextra -Wpedantic -Werror)
target_link_libraries(hyper-compositor PRIVATE PkgConfig::WLROOTS)

install(TARGETS hyper-shell hyper-compositor RUNTIME DESTINATION ${CMAKE_INSTALL_BINDIR})
install(DIRECTORY applications/ DESTINATION ${CMAKE_INSTALL_DATADIR}/hyper-shell/applications)
install(PROGRAMS scripts/start-session.sh
    DESTINATION ${CMAKE_INSTALL_LIBDIR}/hyper-shell
    RENAME start-session)
install(PROGRAMS
    scripts/hyper-inference-launcher
    scripts/hyper-inference-ready
    scripts/hyper-hardware-init
    scripts/hyper-model-provision
    scripts/protocol-smoke-test.sh
    scripts/runtime-headless-test.sh
    DESTINATION ${CMAKE_INSTALL_LIBDIR}/hyper-shell)
install(PROGRAMS scripts/hyper-model-provision
    DESTINATION ${CMAKE_INSTALL_BINDIR})
install(PROGRAMS scripts/hyper-system-snapshot
    DESTINATION ${CMAKE_INSTALL_BINDIR})
install(PROGRAMS scripts/hyper-workstation-acceptance
    DESTINATION ${CMAKE_INSTALL_BINDIR})
install(FILES data/hyper-shell.desktop
    DESTINATION ${CMAKE_INSTALL_DATADIR}/wayland-sessions)
install(FILES data/hypershell-portals.conf
    DESTINATION ${CMAKE_INSTALL_DATADIR}/xdg-desktop-portal)
install(FILES data/10-hyper-pre-transaction-snapshot.hook
    DESTINATION ${CMAKE_INSTALL_DATADIR}/libalpm/hooks)
install(FILES
    data/hyper-inference.service
    data/hyper-hardware-init.service
    DESTINATION ${CMAKE_INSTALL_LIBDIR}/systemd/system)
install(FILES data/hyper-inference.sysusers
    DESTINATION ${CMAKE_INSTALL_LIBDIR}/sysusers.d
    RENAME hyper-inference.conf)
install(FILES data/hyper-inference.tmpfiles
    DESTINATION ${CMAKE_INSTALL_LIBDIR}/tmpfiles.d
    RENAME hyper-inference.conf)
install(FILES data/inference.env
    DESTINATION ${CMAKE_INSTALL_LIBDIR}/hyper-shell)

include(CTest)
if(BUILD_TESTING)
    qt_add_executable(applicationmanager-test
        tests/applicationmanager_test.cpp
        src/applicationmanager.cpp
        src/applicationmanager.h
        src/crashguard.cpp
        src/crashguard.h
    )
    target_include_directories(applicationmanager-test PRIVATE src)
    target_link_libraries(applicationmanager-test PRIVATE Qt6::Core Qt6::Test)
    add_test(NAME applicationmanager COMMAND applicationmanager-test)

    qt_add_executable(crashguard-test
        tests/crashguard_test.cpp
        src/crashguard.cpp
        src/crashguard.h
    )
    target_include_directories(crashguard-test PRIVATE src)
    target_link_libraries(crashguard-test PRIVATE Qt6::Core Qt6::Test)
    add_test(NAME crashguard COMMAND crashguard-test)

    qt_add_executable(compositorconnection-test
        tests/compositorconnection_test.cpp
        src/compositorconnection.cpp
        src/compositorconnection.h
    )
    target_include_directories(compositorconnection-test PRIVATE src)
    target_link_libraries(compositorconnection-test PRIVATE Qt6::Core Qt6::Network Qt6::Test)
    add_test(NAME compositorconnection COMMAND compositorconnection-test)

    qt_add_executable(notificationmanager-test
        tests/notificationmanager_test.cpp
        src/notificationmanager.cpp
        src/notificationmanager.h
    )
    target_include_directories(notificationmanager-test PRIVATE src)
    target_link_libraries(notificationmanager-test PRIVATE
        Qt6::Core Qt6::DBus Qt6::Test)
    add_test(NAME notificationmanager COMMAND notificationmanager-test)

    find_program(HYPER_GRIM grim)
    find_program(HYPER_FOOT foot)
    find_program(HYPER_QTERMINAL qterminal)
    find_program(HYPER_PYTHON python)
    if(HYPER_GRIM AND HYPER_FOOT AND HYPER_QTERMINAL AND HYPER_PYTHON)
        add_test(NAME runtime-headless
            COMMAND ${CMAKE_CURRENT_SOURCE_DIR}/scripts/runtime-headless-test.sh
                $<TARGET_FILE:hyper-compositor> $<TARGET_FILE:hyper-shell>)
        set_tests_properties(runtime-headless PROPERTIES
            TIMEOUT 30
            SKIP_RETURN_CODE 77)
    endif()
endif()
