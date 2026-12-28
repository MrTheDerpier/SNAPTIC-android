cmake_minimum_required(VERSION 3.17)
project(theora_mosh LANGUAGES C CXX)

option(MOSH_EXTENSION "Build the Godot extension" ON)
option(MOSH_TEST "Build the native codec test" OFF)
option(MOSH_SANITIZE "ASAN and UBSAN" OFF)

set(CMAKE_CXX_STANDARD 17)
# Error messages name their source file. Without this they would contain the folder of whoever built it.
add_compile_options(-ffile-prefix-map=${CMAKE_SOURCE_DIR}/=)
set(CMAKE_POSITION_INDEPENDENT_CODE ON)
set(CMAKE_C_VISIBILITY_PRESET hidden)
set(CMAKE_CXX_VISIBILITY_PRESET hidden)
set(CMAKE_C_FLAGS_RELEASE "-O3 -DNDEBUG")
set(CMAKE_CXX_FLAGS_RELEASE "-O3 -DNDEBUG")
if(MOSH_SANITIZE)
	add_compile_options(-fsanitize=address,undefined -fno-omit-frame-pointer -g)
	add_link_options(-fsanitize=address,undefined)
endif()

set(OGG thirdparty/libogg)
set(TH thirdparty/libtheora/lib)
add_library(mosh_codec STATIC
	src/mosh_codec.cpp
	${OGG}/src/bitwise.c ${OGG}/src/framing.c
	${TH}/apiwrapper.c ${TH}/bitpack.c ${TH}/decinfo.c ${TH}/decode.c ${TH}/dequant.c
	${TH}/fragment.c ${TH}/huffdec.c ${TH}/idct.c ${TH}/info.c ${TH}/internal.c
	${TH}/quant.c ${TH}/state.c
	${TH}/analyze.c ${TH}/encfrag.c ${TH}/encinfo.c ${TH}/encode.c ${TH}/enquant.c
	${TH}/fdct.c ${TH}/huffenc.c ${TH}/mathops.c ${TH}/mcenc.c ${TH}/rate.c ${TH}/tokenize.c)
target_include_directories(mosh_codec PUBLIC
	src thirdparty/ogg_config ${OGG}/include thirdparty/libtheora/include)
target_link_libraries(mosh_codec PUBLIC m)

if(MOSH_TEST)
	add_executable(mosh_test test/mosh_test.cpp)
	target_link_libraries(mosh_test PRIVATE mosh_codec)
endif()

if(MOSH_EXTENSION)
	set(GODOTCPP_TARGET template_release CACHE STRING "" FORCE)
	set(GODOTCPP_BUILD_PROFILE ${CMAKE_SOURCE_DIR}/build_profile.json CACHE PATH "" FORCE)
	set(GODOTCPP_SYMBOL_VISIBILITY hidden CACHE STRING "" FORCE)
	add_subdirectory(godot-cpp EXCLUDE_FROM_ALL)
	add_library(theora_mosh SHARED src/theora_mosh.cpp)
	target_link_libraries(theora_mosh PRIVATE mosh_codec godot-cpp)
	target_compile_options(theora_mosh PRIVATE -ffunction-sections -fdata-sections)
	target_link_options(theora_mosh PRIVATE
		-Wl,--gc-sections -Wl,--no-undefined -Wl,-z,max-page-size=16384 -s
		-Wl,--version-script=${CMAKE_SOURCE_DIR}/src/exports.map)
	set_target_properties(theora_mosh PROPERTIES LINK_DEPENDS ${CMAKE_SOURCE_DIR}/src/exports.map)
	if(NOT ANDROID)
		target_link_options(theora_mosh PRIVATE -static-libstdc++ -static-libgcc)
	endif()
endif()
