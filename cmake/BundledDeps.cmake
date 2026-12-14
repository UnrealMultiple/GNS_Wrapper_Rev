# Builds the pinned third_party/protobuf (and, when USE_CRYPTO=OpenSSL,
# third_party/openssl) submodules.
#
# GameNetworkingSockets runs find_package() and check_symbol_exists() during
# its configure step, so the bundled libraries must already exist when it is
# added.  Everything is built below ${CMAKE_BINARY_DIR}, exactly like the
# Linux build: the dependencies are built in build/third_party/ and installed
# into build/deps.
#
# On Windows GNS uses BCrypt (see GNS_WRAPPER_CRYPTO), so only protobuf is
# built, as a static library with the static CRT.

include_guard( GLOBAL )

include( ProcessorCount )
ProcessorCount( _gns_cpu_count )
if( _gns_cpu_count EQUAL 0 )
    set( _gns_cpu_count 1 )
endif()

set( GNS_WRAPPER_DEPS_DIR "${CMAKE_BINARY_DIR}/deps"
     CACHE PATH "Install prefix for the bundled dependencies" )

set( GNS_WRAPPER_HOST_PROTOC ""
     CACHE FILEPATH "Prebuilt host protoc executable (optional when cross-compiling)" )

if( CMAKE_CROSSCOMPILING )
    list( APPEND CMAKE_FIND_ROOT_PATH "${GNS_WRAPPER_DEPS_DIR}" )
endif()

function( _gns_fail_with_log _msg _err_file )
    if( EXISTS "${_err_file}" )
        file( READ "${_err_file}" _err_contents )
        message( FATAL_ERROR "${_msg}, see ${_err_file}:\n${_err_contents}" )
    else()
        message( FATAL_ERROR "${_msg}, see ${_err_file}" )
    endif()
endfunction()

# ---------------------------------------------------------------------------
# protobuf (CMake-based)
# ---------------------------------------------------------------------------

set( _gns_pb_src "${CMAKE_CURRENT_LIST_DIR}/../third_party/protobuf" )
set( _gns_pb_build "${CMAKE_BINARY_DIR}/third_party/protobuf-build" )

# protobuf's CMake project names the archive "libprotobuf" and adds no further
# prefix, so MSVC produces libprotobuf.lib while other toolchains produce
# libprotobuf.a.
if( MSVC )
    set( _gns_pb_library "${GNS_WRAPPER_DEPS_DIR}/lib/libprotobuf.lib" )
    set( _gns_protoc "${GNS_WRAPPER_DEPS_DIR}/bin/protoc.exe" )
else()
    set( _gns_pb_library "${GNS_WRAPPER_DEPS_DIR}/lib/libprotobuf.a" )
    set( _gns_protoc "${GNS_WRAPPER_DEPS_DIR}/bin/protoc" )
endif()

if( NOT EXISTS "${_gns_pb_src}/cmake/CMakeLists.txt" )
    message( FATAL_ERROR
        "third_party/protobuf is missing. Run: git submodule update --init" )
endif()

if( CMAKE_CROSSCOMPILING )
    if( GNS_WRAPPER_HOST_PROTOC )
        set( _gns_protoc "${GNS_WRAPPER_HOST_PROTOC}" )
    else()
        set( _gns_pb_host_build "${CMAKE_BINARY_DIR}/third_party/protobuf-host-build" )
        set( _gns_protoc "${_gns_pb_host_build}/protoc" )
        if( CMAKE_HOST_WIN32 )
            set( _gns_protoc "${_gns_protoc}.exe" )
        endif()

        if( NOT EXISTS "${_gns_protoc}" )
            message( STATUS "Building host protoc for cross-compilation..." )
            file( MAKE_DIRECTORY "${_gns_pb_host_build}" )

            set( _gns_pb_host_gen_args )
            if( CMAKE_GENERATOR AND NOT CMAKE_GENERATOR MATCHES "Visual Studio|Xcode" )
                list( APPEND _gns_pb_host_gen_args -G "${CMAKE_GENERATOR}" )
            endif()

            # CMake exports the outer toolchain's CC/CXX into its own process
            # environment during project(), so explicitly unset them here to
            # ensure host protoc is built with the native host compiler.
            set( _gns_host_env
                "${CMAKE_COMMAND}" -E env
                --unset=CC --unset=CXX
                --unset=CFLAGS --unset=CXXFLAGS --unset=LDFLAGS
                --unset=CMAKE_TOOLCHAIN_FILE
            )

            execute_process(
                COMMAND ${_gns_host_env} "${CMAKE_COMMAND}"
                    -S "${_gns_pb_src}/cmake"
                    -B "${_gns_pb_host_build}"
                    ${_gns_pb_host_gen_args}
                    -DCMAKE_BUILD_TYPE=Release
                    -DCMAKE_CXX_STANDARD=11
                    -DCMAKE_POLICY_VERSION_MINIMUM=3.5
                    -Dprotobuf_BUILD_TESTS=OFF
                    -Dprotobuf_BUILD_SHARED_LIBS=OFF
                    -Dprotobuf_BUILD_EXAMPLES=OFF
                    -Dprotobuf_WITH_ZLIB=OFF
                RESULT_VARIABLE _gns_pb_host_configure
                OUTPUT_FILE "${_gns_pb_host_build}/configure.log"
                ERROR_FILE "${_gns_pb_host_build}/configure.log.err"
            )
            if( NOT _gns_pb_host_configure EQUAL 0 )
                _gns_fail_with_log( "Configuring host protoc failed"
                                    "${_gns_pb_host_build}/configure.log.err" )
            endif()

            execute_process(
                COMMAND ${_gns_host_env} "${CMAKE_COMMAND}" --build "${_gns_pb_host_build}"
                        --config Release
                        --parallel ${_gns_cpu_count} --target protoc
                RESULT_VARIABLE _gns_pb_host_build_result
                OUTPUT_FILE "${_gns_pb_host_build}/build.log"
                ERROR_FILE "${_gns_pb_host_build}/build.log.err"
            )
            if( NOT _gns_pb_host_build_result EQUAL 0 )
                _gns_fail_with_log( "Building host protoc failed"
                                    "${_gns_pb_host_build}/build.log.err" )
            endif()

            execute_process(
                COMMAND "${_gns_protoc}" --version
                RESULT_VARIABLE _gns_pb_host_verify
                OUTPUT_VARIABLE _gns_pb_host_version
                ERROR_VARIABLE _gns_pb_host_verify_err
                OUTPUT_STRIP_TRAILING_WHITESPACE
            )
            if( NOT _gns_pb_host_verify EQUAL 0 )
                message( FATAL_ERROR
                    "Built host protoc (${_gns_protoc}) cannot execute on the host: "
                    "${_gns_pb_host_verify_err}" )
            endif()
            message( STATUS "Built host protoc: ${_gns_pb_host_version}" )
        endif()
    endif()
    set( _gns_pb_need_build FALSE )
    if( NOT EXISTS "${_gns_pb_library}" )
        set( _gns_pb_need_build TRUE )
    endif()
else()
    set( _gns_pb_need_build FALSE )
    if( NOT EXISTS "${_gns_protoc}" OR NOT EXISTS "${_gns_pb_library}" )
        set( _gns_pb_need_build TRUE )
    endif()
endif()

if( _gns_pb_need_build )
    message( STATUS "Building bundled protobuf..." )
    file( MAKE_DIRECTORY "${_gns_pb_build}" )

    # Match the outer build's toolchain.  Without this the dependency can be
    # built for another architecture (or with another runtime) when the outer
    # project does not use the default Visual Studio generator.
    set( _gns_pb_generator_args )
    if( CMAKE_GENERATOR )
        list( APPEND _gns_pb_generator_args -G "${CMAKE_GENERATOR}" )
        if( CMAKE_GENERATOR_PLATFORM )
            list( APPEND _gns_pb_generator_args -A "${CMAKE_GENERATOR_PLATFORM}" )
        endif()
        if( CMAKE_GENERATOR_TOOLSET )
            list( APPEND _gns_pb_generator_args -T "${CMAKE_GENERATOR_TOOLSET}" )
        endif()
    endif()

    if( CMAKE_BUILD_TYPE STREQUAL "MinSizeRel" )
        set( _gns_pb_build_type MinSizeRel )
    else()
        set( _gns_pb_build_type Release )
    endif()

    set( _gns_pb_config_args
        "-DCMAKE_BUILD_TYPE=${_gns_pb_build_type}"
        "-DCMAKE_INSTALL_PREFIX=${GNS_WRAPPER_DEPS_DIR}"
        -DCMAKE_INSTALL_LIBDIR=lib
        -DCMAKE_CXX_STANDARD=11
        -DCMAKE_POLICY_VERSION_MINIMUM=3.5
        -Dprotobuf_BUILD_TESTS=OFF
        -Dprotobuf_BUILD_SHARED_LIBS=OFF
        -Dprotobuf_BUILD_EXAMPLES=OFF
        -Dprotobuf_WITH_ZLIB=OFF
    )
    if( CMAKE_CROSSCOMPILING )
        list( APPEND _gns_pb_config_args -Dprotobuf_BUILD_PROTOC_BINARIES=OFF )
        if( CMAKE_TOOLCHAIN_FILE )
            list( APPEND _gns_pb_config_args "-DCMAKE_TOOLCHAIN_FILE=${CMAKE_TOOLCHAIN_FILE}" )
        else()
            list( APPEND _gns_pb_config_args
                "-DCMAKE_SYSTEM_NAME=${CMAKE_SYSTEM_NAME}"
                "-DCMAKE_SYSTEM_PROCESSOR=${CMAKE_SYSTEM_PROCESSOR}"
                "-DCMAKE_C_COMPILER=${CMAKE_C_COMPILER}"
                "-DCMAKE_CXX_COMPILER=${CMAKE_CXX_COMPILER}"
            )
        endif()
    endif()
    if( MSVC )
        # Keep the dependency on the same static CRT as GNS and the wrapper.
        list( APPEND _gns_pb_config_args -Dprotobuf_MSVC_STATIC_RUNTIME=ON )
    else()
        list( APPEND _gns_pb_config_args -DCMAKE_POSITION_INDEPENDENT_CODE=ON )
    endif()
    if( APPLE )
        if( CMAKE_OSX_ARCHITECTURES )
            list( APPEND _gns_pb_config_args "-DCMAKE_OSX_ARCHITECTURES=${CMAKE_OSX_ARCHITECTURES}" )
        endif()
        if( CMAKE_OSX_DEPLOYMENT_TARGET )
            list( APPEND _gns_pb_config_args "-DCMAKE_OSX_DEPLOYMENT_TARGET=${CMAKE_OSX_DEPLOYMENT_TARGET}" )
        endif()
        if( CMAKE_OSX_SYSROOT )
            list( APPEND _gns_pb_config_args "-DCMAKE_OSX_SYSROOT=${CMAKE_OSX_SYSROOT}" )
        endif()
    endif()
    if( GNS_WRAPPER_LTO )
        list( APPEND _gns_pb_config_args
            -DCMAKE_POLICY_DEFAULT_CMP0069=NEW
            -DCMAKE_INTERPROCEDURAL_OPTIMIZATION=ON
        )
    endif()
    if( GNS_WRAPPER_STRIP )
        if( MSVC )
            list( APPEND _gns_pb_config_args
                "-DCMAKE_C_FLAGS=${CMAKE_C_FLAGS} /Gy /Gw"
                "-DCMAKE_CXX_FLAGS=${CMAKE_CXX_FLAGS} /Gy /Gw"
            )
        elseif( UNIX AND NOT APPLE )
            list( APPEND _gns_pb_config_args
                "-DCMAKE_C_FLAGS=${CMAKE_C_FLAGS} -ffunction-sections -fdata-sections"
                "-DCMAKE_CXX_FLAGS=${CMAKE_CXX_FLAGS} -ffunction-sections -fdata-sections"
            )
        endif()
    endif()

    execute_process(
        COMMAND "${CMAKE_COMMAND}"
            -S "${_gns_pb_src}/cmake"
            -B "${_gns_pb_build}"
            ${_gns_pb_generator_args}
            ${_gns_pb_config_args}
        RESULT_VARIABLE _gns_pb_configure
        OUTPUT_FILE "${_gns_pb_build}/configure.log"
        ERROR_FILE "${_gns_pb_build}/configure.log.err"
    )
    if( NOT _gns_pb_configure EQUAL 0 )
        _gns_fail_with_log( "Configuring bundled protobuf failed"
                            "${_gns_pb_build}/configure.log.err" )
    endif()

    execute_process(
        COMMAND "${CMAKE_COMMAND}" --build "${_gns_pb_build}"
                --config ${_gns_pb_build_type}
                --parallel ${_gns_cpu_count} --target install
        RESULT_VARIABLE _gns_pb_build_result
        OUTPUT_FILE "${_gns_pb_build}/build.log"
        ERROR_FILE "${_gns_pb_build}/build.log.err"
    )
    if( NOT _gns_pb_build_result EQUAL 0 )
        _gns_fail_with_log( "Building bundled protobuf failed"
                            "${_gns_pb_build}/build.log.err" )
    endif()
endif()

set( Protobuf_INCLUDE_DIR "${GNS_WRAPPER_DEPS_DIR}/include"
     CACHE PATH "" FORCE )
set( Protobuf_LIBRARY "${_gns_pb_library}" CACHE FILEPATH "" FORCE )
set( Protobuf_LIBRARY_RELEASE "${_gns_pb_library}" CACHE FILEPATH "" FORCE )
set( Protobuf_LIBRARY_DEBUG "${_gns_pb_library}" CACHE FILEPATH "" FORCE )
set( Protobuf_PROTOC_EXECUTABLE "${_gns_protoc}" CACHE FILEPATH "" FORCE )
set( Protobuf_USE_STATIC_LIBS ON CACHE BOOL "" FORCE )

# ---------------------------------------------------------------------------
# OpenSSL (perl Configure based)
#
# Only needed for the OpenSSL crypto backend.  Windows defaults to BCrypt,
# which uses the OS primitives and therefore has no dependency to build.
# ---------------------------------------------------------------------------

if( GNS_WRAPPER_CRYPTO STREQUAL "OpenSSL" )
    set( _gns_ssl_src "${CMAKE_CURRENT_LIST_DIR}/../third_party/openssl" )
    set( _gns_ssl_build "${CMAKE_BINARY_DIR}/third_party/openssl-build" )

    if( NOT EXISTS "${_gns_ssl_src}/Configure" )
        message( FATAL_ERROR
            "third_party/openssl is missing. Run: git submodule update --init" )
    endif()

    if( NOT EXISTS "${GNS_WRAPPER_DEPS_DIR}/lib/libcrypto.a" )
        message( STATUS "Building bundled OpenSSL..." )
        file( MAKE_DIRECTORY "${_gns_ssl_build}" )

        set( _gns_ssl_env_vars )
        if( APPLE )
            if( CMAKE_OSX_ARCHITECTURES )
                list( LENGTH CMAKE_OSX_ARCHITECTURES _gns_osx_arch_count )
                if( NOT _gns_osx_arch_count EQUAL 1 )
                    message( FATAL_ERROR
                        "Bundled OpenSSL requires a single architecture in "
                        "CMAKE_OSX_ARCHITECTURES (got: ${CMAKE_OSX_ARCHITECTURES})" )
                endif()
                set( _gns_osx_arch "${CMAKE_OSX_ARCHITECTURES}" )
            else()
                set( _gns_osx_arch "${CMAKE_SYSTEM_PROCESSOR}" )
            endif()

            if( _gns_osx_arch STREQUAL "arm64" OR _gns_osx_arch STREQUAL "aarch64" )
                set( _gns_ssl_arch_target "darwin64-arm64-cc" )
            elseif( _gns_osx_arch STREQUAL "x86_64" OR _gns_osx_arch STREQUAL "AMD64" )
                set( _gns_ssl_arch_target "darwin64-x86_64-cc" )
            else()
                message( FATAL_ERROR
                    "Unsupported macOS architecture for bundled OpenSSL: ${_gns_osx_arch}" )
            endif()

            set( _gns_ssl_configure_cmd
                perl "${_gns_ssl_src}/Configure" "${_gns_ssl_arch_target}"
                no-shared no-tests no-zlib
                --prefix=${GNS_WRAPPER_DEPS_DIR}
                --openssldir=${GNS_WRAPPER_DEPS_DIR}/ssl
                --libdir=lib
            )
            if( CMAKE_OSX_DEPLOYMENT_TARGET )
                list( APPEND _gns_ssl_configure_cmd
                    "-mmacosx-version-min=${CMAKE_OSX_DEPLOYMENT_TARGET}" )
            endif()
            if( GNS_WRAPPER_LTO )
                list( APPEND _gns_ssl_configure_cmd "-flto=thin" )
            endif()
            if( CMAKE_OSX_SYSROOT )
                list( APPEND _gns_ssl_env_vars "SDKROOT=${CMAKE_OSX_SYSROOT}" )
            endif()
        else()
            if( CMAKE_CROSSCOMPILING )
                if( CMAKE_SYSTEM_PROCESSOR MATCHES "^(aarch64|arm64)$" )
                    set( _gns_ssl_arch_target "linux-aarch64" )
                elseif( CMAKE_SYSTEM_PROCESSOR MATCHES "^arm" )
                    set( _gns_ssl_arch_target "linux-armv4" )
                elseif( CMAKE_SYSTEM_PROCESSOR MATCHES "^(x86_64|AMD64)$" )
                    set( _gns_ssl_arch_target "linux-x86_64" )
                elseif( CMAKE_SYSTEM_PROCESSOR MATCHES "^(i[3-6]86|x86)$" )
                    set( _gns_ssl_arch_target "linux-x86" )
                else()
                    message( FATAL_ERROR
                        "Unsupported cross-compile Linux architecture for bundled OpenSSL: "
                        "${CMAKE_SYSTEM_PROCESSOR}" )
                endif()

                set( _gns_ssl_configure_cmd
                    perl "${_gns_ssl_src}/Configure" "${_gns_ssl_arch_target}"
                    -fPIC no-shared no-tests no-zlib
                    --prefix=${GNS_WRAPPER_DEPS_DIR}
                    --openssldir=${GNS_WRAPPER_DEPS_DIR}/ssl
                    --libdir=lib
                )
                list( APPEND _gns_ssl_env_vars "CC=${CMAKE_C_COMPILER}" )
            else()
                # Ensure PIC so static archives can be linked into libGNS_Wrapper.so
                # on architectures with strict shared-object relocation rules (e.g. aarch64).
                set( _gns_ssl_configure_cmd
                    sh "${_gns_ssl_src}/config"
                    -fPIC no-shared no-tests no-zlib
                    --prefix=${GNS_WRAPPER_DEPS_DIR}
                    --openssldir=${GNS_WRAPPER_DEPS_DIR}/ssl
                    --libdir=lib
                )
            endif()
            if( GNS_WRAPPER_STRIP )
                list( APPEND _gns_ssl_configure_cmd
                    -ffunction-sections -fdata-sections )
            endif()
            if( GNS_WRAPPER_LTO )
                if( CMAKE_C_COMPILER_ID STREQUAL "GNU" )
                    # Fat LTO objects allow GNS's non-LTO check_symbol_exists() probes
                    # to succeed while still giving full LTO on the final link.
                    list( APPEND _gns_ssl_configure_cmd
                        -flto=auto -ffat-lto-objects )
                elseif( CMAKE_C_COMPILER_ID MATCHES "Clang" )
                    list( APPEND _gns_ssl_configure_cmd -flto=thin )
                endif()
                if( CMAKE_C_COMPILER_AR )
                    list( APPEND _gns_ssl_env_vars "AR=${CMAKE_C_COMPILER_AR}" )
                elseif( CMAKE_CROSSCOMPILING AND CMAKE_AR )
                    list( APPEND _gns_ssl_env_vars "AR=${CMAKE_AR}" )
                endif()
                if( CMAKE_C_COMPILER_RANLIB )
                    list( APPEND _gns_ssl_env_vars "RANLIB=${CMAKE_C_COMPILER_RANLIB}" )
                elseif( CMAKE_CROSSCOMPILING AND CMAKE_RANLIB )
                    list( APPEND _gns_ssl_env_vars "RANLIB=${CMAKE_RANLIB}" )
                endif()
            elseif( CMAKE_CROSSCOMPILING )
                if( CMAKE_AR )
                    list( APPEND _gns_ssl_env_vars "AR=${CMAKE_AR}" )
                endif()
                if( CMAKE_RANLIB )
                    list( APPEND _gns_ssl_env_vars "RANLIB=${CMAKE_RANLIB}" )
                endif()
            endif()
        endif()

        set( _gns_ssl_env_prefix )
        if( _gns_ssl_env_vars )
            set( _gns_ssl_env_prefix "${CMAKE_COMMAND}" -E env ${_gns_ssl_env_vars} )
        endif()

        execute_process(
            COMMAND ${_gns_ssl_env_prefix} ${_gns_ssl_configure_cmd}
            WORKING_DIRECTORY "${_gns_ssl_build}"
            RESULT_VARIABLE _gns_ssl_configure
            OUTPUT_FILE "${_gns_ssl_build}/configure.log"
            ERROR_FILE "${_gns_ssl_build}/configure.log.err"
        )
        if( NOT _gns_ssl_configure EQUAL 0 )
            _gns_fail_with_log( "Configuring bundled OpenSSL failed"
                                "${_gns_ssl_build}/configure.log.err" )
        endif()

        foreach( _gns_ssl_target build_libs install_dev )
            execute_process(
                COMMAND ${_gns_ssl_env_prefix}
                    make -j${_gns_cpu_count} ${_gns_ssl_target}
                WORKING_DIRECTORY "${_gns_ssl_build}"
                RESULT_VARIABLE _gns_ssl_result
                OUTPUT_FILE "${_gns_ssl_build}/${_gns_ssl_target}.log"
                ERROR_FILE "${_gns_ssl_build}/${_gns_ssl_target}.log.err"
            )
            if( NOT _gns_ssl_result EQUAL 0 )
                _gns_fail_with_log( "OpenSSL target ${_gns_ssl_target} failed"
                                    "${_gns_ssl_build}/${_gns_ssl_target}.log.err" )
            endif()
        endforeach()
    endif()

    set( OPENSSL_ROOT_DIR "${GNS_WRAPPER_DEPS_DIR}" CACHE PATH "" FORCE )
    set( OPENSSL_INCLUDE_DIR "${GNS_WRAPPER_DEPS_DIR}/include" CACHE PATH "" FORCE )
    set( OPENSSL_CRYPTO_LIBRARY "${GNS_WRAPPER_DEPS_DIR}/lib/libcrypto.a"
         CACHE FILEPATH "" FORCE )
    set( OPENSSL_SSL_LIBRARY "${GNS_WRAPPER_DEPS_DIR}/lib/libssl.a"
         CACHE FILEPATH "" FORCE )
    set( OPENSSL_USE_STATIC_LIBS ON CACHE BOOL "" FORCE )

    # FindOpenSSL reads pkg-config metadata to discover static link dependencies.
    # Without this the system openssl.pc advertises zlib/brotli/zstd, which the
    # bundled static build does not need (and those targets may not exist).
    set( ENV{PKG_CONFIG_PATH} "${GNS_WRAPPER_DEPS_DIR}/lib/pkgconfig" )
    set( ENV{PKG_CONFIG_LIBDIR} "${GNS_WRAPPER_DEPS_DIR}/lib/pkgconfig" )
endif()

# Imported targets (OpenSSL::Crypto, protobuf::libprotobuf) default to
# -isystem / -external:I, which causes CMake to demote even a matching
# include_directories(BEFORE ...) entry to a system include — losing to
# /usr/local/include on Intel macOS (Homebrew OpenSSL 3 / protobuf headers).
# Disable imported-system demotion and prepend the bundled headers with -I so
# headers always match the bundled static archives.
set( CMAKE_NO_SYSTEM_FROM_IMPORTED ON )
include_directories( BEFORE "${GNS_WRAPPER_DEPS_DIR}/include" )
