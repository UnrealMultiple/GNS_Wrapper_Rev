# GNS_Wrapper

## Getting the sources

```sh
git clone --depth 1 https://github.com/UnrealMultiple/GNS_Wrapper_Rev.git
cd GNS_Wrapper_Rev
git submodule update --init --depth 1
```

## Linux (x64 / arm64 / arm)

```sh
# native (x64 / arm64)
cmake -S . -B build -DCMAKE_BUILD_TYPE=Release -DGNS_WRAPPER_BUILD_GNS=ON -DGNS_WRAPPER_LINK_STATIC=ON
cmake --build build -j

# cross-compile 32-bit ARM (armhf, requires g++-arm-linux-gnueabihf)
cmake -S . -B build -DCMAKE_TOOLCHAIN_FILE=cmake/toolchain-linux-arm.cmake -DCMAKE_BUILD_TYPE=Release -DGNS_WRAPPER_BUILD_GNS=ON -DGNS_WRAPPER_LINK_STATIC=ON
cmake --build build -j
```

## macOS (arm64 / x64)

```sh
# arm64 (Apple Silicon)
cmake -S . -B build -DCMAKE_BUILD_TYPE=Release -DCMAKE_OSX_ARCHITECTURES=arm64 -DCMAKE_OSX_DEPLOYMENT_TARGET=11.0 -DGNS_WRAPPER_BUILD_GNS=ON -DGNS_WRAPPER_LINK_STATIC=ON
cmake --build build -j

# x64 (Intel)
cmake -S . -B build -DCMAKE_BUILD_TYPE=Release -DCMAKE_OSX_ARCHITECTURES=x86_64 -DCMAKE_OSX_DEPLOYMENT_TARGET=11.0 -DGNS_WRAPPER_BUILD_GNS=ON -DGNS_WRAPPER_LINK_STATIC=ON
cmake --build build -j
```

## Windows

Run from an x64 Visual Studio developer prompt (CMake 3.16+, Ninja):

```bat
cmake -S . -B build -G Ninja -DCMAKE_BUILD_TYPE=Release
cmake --build build
```

## Prebuilt binaries

Release builds are available on [GitHub Releases](https://github.com/UnrealMultiple/GNS_Wrapper_Rev/releases); CI builds from `master` are available on [GitHub Actions](https://github.com/UnrealMultiple/GNS_Wrapper_Rev/actions).

## NuGet

```sh
dotnet add package GNSWrapper.Native
```
