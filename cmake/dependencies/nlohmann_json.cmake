#
# Copyright (C) 2026  Autodesk, Inc. All Rights Reserved.
#
# Modified for the UTV project. Copyright (C) 2026  Makai Systems. All Rights Reserved.
#
# SPDX-License-Identifier: Apache-2.0
#
# nlohmann/json https://github.com/nlohmann/json (header-only, MIT). Used by IPCore's BrushCatalogue to read the brush catalogue.
#
# 1. Use an installed copy if there is one: Homebrew (nlohmann-json) on macOS and Linux, vcpkg/OpenUTVDeps on Windows. BrushCatalogue needs 3.11 or newer
#    (NLOHMANN_DEFINE_TYPE_NON_INTRUSIVE_WITH_DEFAULT).
# 2. Otherwise fetch the pinned release archive. It is header-only, so nothing is built, installed or staged.
#
# Either way, IPCore links nlohmann_json::nlohmann_json.
#

SET(_nlohmann_json_fetch_version
    "3.12.0"
)
SET(_nlohmann_json_fetch_sha256
    "42f6e95cad6ec532fd372391373363b62a14af6d771056dbfc86160e6dfff7aa"
)

FIND_PACKAGE(nlohmann_json 3.11 CONFIG QUIET)

IF(nlohmann_json_FOUND
   AND TARGET nlohmann_json::nlohmann_json
)
  # Imported targets are local to this directory; IPCore is configured elsewhere.
  SET_PROPERTY(
    TARGET nlohmann_json::nlohmann_json
    PROPERTY IMPORTED_GLOBAL TRUE
  )
  SET(_nlohmann_json_version
      "${nlohmann_json_VERSION}"
  )
  MESSAGE(STATUS "Found nlohmann/json: ${nlohmann_json_VERSION} (${nlohmann_json_DIR})")
ELSE()
  MESSAGE(STATUS "nlohmann/json 3.11+ not found. Fetching nlohmann/json ${_nlohmann_json_fetch_version}...")
  INCLUDE(FetchContent)

  # Not the top-level project, so its tests and install rules are already off by default. Keep them off explicitly; its option() calls honour these normal
  # variables (CMP0077).
  SET(JSON_BuildTests
      OFF
  )
  SET(JSON_Install
      OFF
  )

  FETCHCONTENT_DECLARE(
    nlohmann_json
    URL https://github.com/nlohmann/json/releases/download/v${_nlohmann_json_fetch_version}/json.tar.xz
    URL_HASH SHA256=${_nlohmann_json_fetch_sha256}
    DOWNLOAD_EXTRACT_TIMESTAMP TRUE SYSTEM
  )
  FETCHCONTENT_MAKEAVAILABLE(nlohmann_json)

  IF(NOT TARGET nlohmann_json::nlohmann_json)
    MESSAGE(FATAL_ERROR "nlohmann/json ${_nlohmann_json_fetch_version} was fetched but did not define nlohmann_json::nlohmann_json")
  ENDIF()
  SET(_nlohmann_json_version
      "${_nlohmann_json_fetch_version}"
  )
ENDIF()

# This file is included from cmake/dependencies (a subdirectory), so cache the version for the about box and the summary below.
SET(RV_DEPS_NLOHMANN_JSON_VERSION
    "${_nlohmann_json_version}"
    CACHE STRING "" FORCE
)
