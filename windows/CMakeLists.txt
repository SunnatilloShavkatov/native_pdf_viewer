# FetchContent_MakeAvailable needs CMake 3.14. Do not raise it: Flutter supports Visual Studio versions that ship it.
cmake_minimum_required(VERSION 3.14)

project(native_pdf_viewer_library LANGUAGES CXX)

include("${CMAKE_CURRENT_SOURCE_DIR}/../cmake/pdfium.cmake")
native_pdf_viewer_fetch_pdfium(pdfium_library)

# Libraries that the app bundles.
set(native_pdf_viewer_bundled_libraries
  "${pdfium_library}"
  PARENT_SCOPE
)
