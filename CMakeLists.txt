cmake_minimum_required( VERSION 3.16 )
project( GNS_Wrapper LANGUAGES C CXX )

# ---------------------------------------------------------------------------
# GameNetworkingSockets source / headers
# ---------------------------------------------------------------------------

set( GNS_ROOT "${CMAKE_CURRENT_SOURCE_DIR}/GameNetworkingSockets"
     CACHE PATH "GameNetworkingSockets submodule checkout" )

option( GNS_WRAPPER_BUILD_GNS
        "Build GameNetworkingSockets from GNS_ROOT instead of using a prebuilt library"
        ON )

option( GNS_WRAPPER_LINK_STATIC
        "Link GameNetworkingSockets statically (the Linux original did this)"
        ON )

set( GNS_WRAPPER_GNS_LIBRARY ""
     CACHE FILEPATH "Override: prebuilt GNS library or import library (e.g. steamnetworkingsockets.lib)" )

option( GNS_WRAPPER_ORIGINAL_FLAGS
        "Reproduce the observed GCC 8.3 flags (-O3 -g1, non-strict aliasing, etc.)"
        OFF )

option( GNS_WRAPPER_BUNDLED_DEPS
        "Build protobuf (and OpenSSL when selected) from the pinned third_party/ submodules"
        ON )

option( GNS_WRAPPER_LTO
        "Enable link-time optimization (IPO/LTO)"
        ON )

option( GNS_WRAPPER_STRIP
        "Strip unneeded/debug symbols and enable dead-code elimination"
        ON )

# Windows static builds use the OS BCrypt primitives, so no OpenSSL is needed.
# BCrypt also requires no imported DLL: the whole wrapper links statically.
if( WIN32 )
    set( _gns_default_crypto BCrypt )
else()
    set( _gns_default_crypto OpenSSL )
endif()
set( GNS_WRAPPER_CRYPTO "${_gns_default_crypto}" CACHE STRING
     "GNS crypto backend (BCrypt on Windows, OpenSSL elsewhere)" )

# ---------------------------------------------------------------------------
# LTO / dead-code elimination
# ---------------------------------------------------------------------------

if( GNS_WRAPPER_LTO )
    include( CheckIPOSupported )
    check_ipo_supported( RESULT _gns_ipo_supported OUTPUT _gns_ipo_error )
    if( _gns_ipo_supported )
        if( CMAKE_CONFIGURATION_TYPES )
            set( CMAKE_INTERPROCEDURAL_OPTIMIZATION_RELEASE ON )
            set( CMAKE_INTERPROCEDURAL_OPTIMIZATION_MINSIZEREL ON )
            set( CMAKE_INTERPROCEDURAL_OPTIMIZATION_RELWITHDEBINFO ON )
        elseif( NOT CMAKE_BUILD_TYPE STREQUAL "Debug" )
            set( CMAKE_INTERPROCEDURAL_OPTIMIZATION ON )
        endif()
    else()
        message( WARNING
            "GNS_WRAPPER_LTO requested but IPO is not supported: ${_gns_ipo_error}" )
        set( GNS_WRAPPER_LTO OFF )
    endif()
endif()

if( GNS_WRAPPER_STRIP AND NOT CMAKE_BUILD_TYPE STREQUAL "Debug" )
    if( MSVC )
        add_compile_options(
            "$<$<NOT:$<CONFIG:Debug>>:/Gy>"
            "$<$<NOT:$<CONFIG:Debug>>:/Gw>"
        )
    elseif( UNIX AND NOT APPLE )
        add_compile_options( -ffunction-sections -fdata-sections )
    endif()
endif()

# ---------------------------------------------------------------------------
# Build or find GNS
# ---------------------------------------------------------------------------

if( GNS_WRAPPER_BUILD_GNS )
    if( GNS_WRAPPER_BUNDLED_DEPS )
        include( cmake/BundledDeps.cmake )
    endif()

    set( USE_CRYPTO "${GNS_WRAPPER_CRYPTO}" CACHE STRING "" FORCE )

    if( MSVC )
        # GNS and protobuf must use the same CRT as the wrapper (which is
        # already forced to MultiThreaded below).  CMAKE_MSVC_RUNTIME_LIBRARY
        # is what actually applies the flag under CMP0091; GNS' legacy
        # /MD -> /MT replacement no longer sees /MD in the default flags.
        set( MSVC_CRT_STATIC ON CACHE BOOL "" FORCE )
        set( CMAKE_MSVC_RUNTIME_LIBRARY
             "MultiThreaded$<$<CONFIG:Debug>:Debug>" CACHE STRING "" FORCE )
    endif()

    if( GNS_WRAPPER_LINK_STATIC )
        set( BUILD_STATIC_LIB ON  CACHE BOOL "" FORCE )
        set( BUILD_SHARED_LIB OFF CACHE BOOL "" FORCE )
    else()
        set( BUILD_STATIC_LIB OFF CACHE BOOL "" FORCE )
        set( BUILD_SHARED_LIB ON  CACHE BOOL "" FORCE )
    endif()
    set( BUILD_EXAMPLES OFF CACHE BOOL "" FORCE )
    set( BUILD_TESTS    OFF CACHE BOOL "" FORCE )
    set( BUILD_TOOLS    OFF CACHE BOOL "" FORCE )
    if( GNS_WRAPPER_LTO AND NOT CMAKE_CONFIGURATION_TYPES AND NOT CMAKE_BUILD_TYPE STREQUAL "Debug" )
        set( LTO ON CACHE BOOL "" FORCE )
    else()
        set( LTO OFF CACHE BOOL "" FORCE )
    endif()
    set( CMAKE_POSITION_INDEPENDENT_CODE ON CACHE BOOL "" FORCE )

    add_subdirectory( ${GNS_ROOT} ${CMAKE_BINARY_DIR}/GameNetworkingSockets )

    if( GNS_WRAPPER_BUNDLED_DEPS )
        foreach( _gns_dep_tgt OpenSSL::Crypto OpenSSL::SSL protobuf::libprotobuf )
            if( TARGET ${_gns_dep_tgt} )
                set_property( TARGET ${_gns_dep_tgt} PROPERTY
                    INTERFACE_SYSTEM_INCLUDE_DIRECTORIES "" )
            endif()
        endforeach()
    endif()

    if( GNS_WRAPPER_LINK_STATIC )
        set( GNS_LINK_TARGET GameNetworkingSockets_s )
        # Suppress STEAMNETWORKINGSOCKETS_FOREXPORT (__declspec(dllexport) /
        # default visibility) on the static library so GNS's internal C API
        # symbols do not leak into GNS_Wrapper's export table and can be
        # dead-stripped by the linker.
        target_compile_definitions( GameNetworkingSockets_s PUBLIC
            STEAMNETWORKINGSOCKETS_STATIC_LINK )
    else()
        set( GNS_LINK_TARGET GameNetworkingSockets )
    endif()
elseif( GNS_WRAPPER_GNS_LIBRARY )
    set( GNS_LINK_TARGET ${GNS_WRAPPER_GNS_LIBRARY} )
else()
    message( FATAL_ERROR
        "Set GNS_WRAPPER_GNS_LIBRARY to a prebuilt GNS/steamnetworkingsockets "
        "library, or enable GNS_WRAPPER_BUILD_GNS." )
endif()

# ---------------------------------------------------------------------------
# Wrapper
# ---------------------------------------------------------------------------

add_library( GNS_Wrapper SHARED
    PluginSource/GNS_API.cpp
)

# The original Linux .so contains main() (DWARF: main.cpp @ 0xde40);
# the Windows DLL and macOS dylib do not.
if( UNIX AND NOT APPLE )
    target_sources( GNS_Wrapper PRIVATE
        PluginSource/LinuxProject/GNS_Wrapper/main.cpp )
endif()

target_include_directories( GNS_Wrapper PRIVATE "${GNS_ROOT}/include" )

target_link_libraries( GNS_Wrapper PRIVATE ${GNS_LINK_TARGET} )

set_target_properties( GNS_Wrapper PROPERTIES
    CXX_STANDARD 11
    CXX_STANDARD_REQUIRED ON
    CXX_EXTENSIONS ON
    OUTPUT_NAME GNS_Wrapper
)

if( WIN32 )
    # The Windows original imported only KERNEL32 (plus GNS), i.e. static CRT.
    if( MSVC )
        set_property( TARGET GNS_Wrapper PROPERTY
            MSVC_RUNTIME_LIBRARY "MultiThreaded$<$<CONFIG:Debug>:Debug>" )
        target_sources( GNS_Wrapper PRIVATE PluginSource/GNS_Wrapper.def )
        if( GNS_WRAPPER_STRIP )
            target_link_options( GNS_Wrapper PRIVATE
                "$<$<NOT:$<CONFIG:Debug>>:/INCREMENTAL:NO>"
                "$<$<NOT:$<CONFIG:Debug>>:/OPT:REF>"
                "$<$<NOT:$<CONFIG:Debug>>:/OPT:ICF>"
                "$<$<NOT:$<CONFIG:Debug>>:/DEBUG:NONE>"
            )
        endif()
    endif()
elseif( APPLE )
    set_target_properties( GNS_Wrapper PROPERTIES
        BUILD_WITH_INSTALL_RPATH TRUE
        INSTALL_RPATH "@loader_path"
        INSTALL_NAME_DIR "@rpath"
    )
    target_link_options( GNS_Wrapper PRIVATE
        "-Wl,-exported_symbols_list,${CMAKE_CURRENT_SOURCE_DIR}/PluginSource/GNS_Wrapper.exp"
    )
    if( GNS_WRAPPER_STRIP AND NOT CMAKE_BUILD_TYPE STREQUAL "Debug" )
        target_link_options( GNS_Wrapper PRIVATE "-Wl,-dead_strip" )
        add_custom_command( TARGET GNS_Wrapper POST_BUILD
            COMMAND strip -x "$<TARGET_FILE:GNS_Wrapper>"
            COMMAND codesign --force --sign - "$<TARGET_FILE:GNS_Wrapper>"
            COMMENT "Stripping and ad-hoc signing libGNS_Wrapper.dylib"
            VERBATIM
        )
    endif()
else()
    # Original libGNS_Wrapper.so: RUNPATH $ORIGIN, BIND_NOW, no SONAME.
    set_target_properties( GNS_Wrapper PROPERTIES
        BUILD_WITH_INSTALL_RPATH TRUE
        INSTALL_RPATH "$ORIGIN"
        NO_SONAME TRUE
    )
    target_link_options( GNS_Wrapper PRIVATE
        "-Wl,-z,now"
        "-Wl,--version-script=${CMAKE_CURRENT_SOURCE_DIR}/PluginSource/GNS_Wrapper.map"
    )
    if( GNS_WRAPPER_STRIP AND NOT CMAKE_BUILD_TYPE STREQUAL "Debug" )
        target_link_options( GNS_Wrapper PRIVATE
            "-Wl,--gc-sections"
            "-Wl,--strip-all"
        )
    endif()

    # 32-bit architectures (e.g. linux-arm) may require libatomic for 64-bit
    # std::atomic operations used by GNS and protobuf.
    include( CheckCXXSourceCompiles )
    include( CMakePushCheckState )
    cmake_push_check_state()
    set( CMAKE_REQUIRED_FLAGS "-std=c++11" )
    check_cxx_source_compiles( "
        #include <atomic>
        #include <cstdint>
        int main() {
            std::atomic<uint64_t> v(0);
            uint64_t x = v.load();
            v.store(x + 1);
            v.fetch_add(1);
            v.exchange(3);
            v.compare_exchange_strong(x, 2);
            return static_cast<int>(v.load());
        }
    " _gns_has_builtin_atomic64 )
    cmake_pop_check_state()
    if( NOT _gns_has_builtin_atomic64 )
        target_link_libraries( GNS_Wrapper PRIVATE atomic )
    endif()
endif()

if( GNS_WRAPPER_ORIGINAL_FLAGS AND CMAKE_CXX_COMPILER_ID MATCHES "GNU|Clang" )
    target_compile_options( GNS_Wrapper PRIVATE
        -O3
        -g1
        -fno-strict-aliasing
        -fomit-frame-pointer
        -fthreadsafe-statics
        -fexceptions
        -frtti
    )
endif()
