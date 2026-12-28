# Puts the PDFium library of the target into the app. Included by windows/CMakeLists.txt and linux/CMakeLists.txt.
#
# The archive comes from a fixed release of https://github.com/bblanchon/pdfium-binaries and must match its SHA-256.
# To update PDFium, change the version and all four hashes together; the release page lists them.
#
# A build without internet access: unpack the archive and pass its directory as FETCHCONTENT_SOURCE_DIR_PDFIUM, in CMake
# or as an environment variable.

set(PDFIUM_VERSION "8230")

set(PDFIUM_SHA256_win-x64 "87e9e231c61305fb571cd18e2fa19f9d95a2f3604bd2214a82153da9bfaebdfa")
set(PDFIUM_SHA256_win-arm64 "30d2aa5c8f29a75bb3cb4c722c41231b4c81eb0712125f1fc36a19d08e6d5fe9")
set(PDFIUM_SHA256_linux-x64 "c6574db9540041abed514ec5ab51a764a281b9c36bee764b81397ac39ead63a8")
set(PDFIUM_SHA256_linux-arm64 "2aa7b6864f8640a3d529ccbb9658c57c43a95eb311e0e6eafcf663dd44ae5842")

# Sets <out> to the path of the library for the target platform.
function(native_pdf_viewer_fetch_pdfium out)
  # The flutter tool passes FLUTTER_TARGET_PLATFORM, for example linux-arm64. An IDE may run CMake without it.
  if(FLUTTER_TARGET_PLATFORM)
    set(target "${FLUTTER_TARGET_PLATFORM}")
  else()
    set(target "${CMAKE_SYSTEM_PROCESSOR}")
  endif()
  string(TOLOWER "${target}" target)

  if(target MATCHES "(arm64|aarch64)$")
    set(arch "arm64")
  elseif(target MATCHES "(x64|x86_64|amd64)$")
    set(arch "x64")
  else()
    message(FATAL_ERROR "native_pdf_viewer supports x64 and arm64 only, not '${target}'.")
  endif()

  if(WIN32)
    set(platform "win-${arch}")
    set(library "bin/pdfium.dll")
  else()
    set(platform "linux-${arch}")
    set(library "lib/libpdfium.so")
  endif()

  if(NOT FETCHCONTENT_SOURCE_DIR_PDFIUM AND DEFINED ENV{FETCHCONTENT_SOURCE_DIR_PDFIUM})
    file(TO_CMAKE_PATH "$ENV{FETCHCONTENT_SOURCE_DIR_PDFIUM}" FETCHCONTENT_SOURCE_DIR_PDFIUM)
  endif()

  if(POLICY CMP0135)
    cmake_policy(SET CMP0135 NEW)
  endif()
  include(FetchContent)
  FetchContent_Declare(pdfium
    URL "https://github.com/bblanchon/pdfium-binaries/releases/download/chromium%2F${PDFIUM_VERSION}/pdfium-${platform}.tgz"
    URL_HASH "SHA256=${PDFIUM_SHA256_${platform}}"
    TLS_VERIFY ON
  )
  FetchContent_MakeAvailable(pdfium)

  if(NOT EXISTS "${pdfium_SOURCE_DIR}/${library}")
    message(FATAL_ERROR "native_pdf_viewer: '${pdfium_SOURCE_DIR}' has no ${library}.")
  endif()
  set(${out} "${pdfium_SOURCE_DIR}/${library}" PARENT_SCOPE)
endfunction()
