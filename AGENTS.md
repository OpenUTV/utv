# OpenUTV Developer & Agent Guide (`AGENTS.md`)

This document serves as an operational manual, architectural reference, and workflow guide for AI coding assistants and developers working on the OpenUTV codebase.

---

## 1. Development Environment & Commit Rules

### 1.1 GPG Signed Commits

All commits to the OpenUTV repository **must be GPG signed** (`git commit -S`).

- Local config key: `user.signingkey` is configured with an Ed25519 key (e.g. `Michael Oliver <mcoliver@gmail.com>`).
- Global/repo setting: `commit.gpgsign = true`.
- To verify a commit: `git log -1 --show-signature`.

### 1.2 Pre-Commit Hooks

Pre-commit checks are configured via `.pre-commit-config.yaml`:

- **`cmake-format`**: Enforces CMake syntax and indentation.
- **`ruff-check`** & **`ruff-format`**: Python linting and formatting.
- **`clang-format`**: C/C++ formatting according to `.clang-format`.
- **`markdownlint`**: Markdown style rules according to `.markdownlint.yaml`.

#### Running Pre-Commit

- **Always run on staged files**:

  ```bash
  git add <modified-files>
  pre-commit run
  ```

- **Windows Caveat with Symlinks**:
  On Windows, git checkouts with `core.symlinks = false` check out repository symlinks (such as `src/lib/mu/MuQt6/qt2mu.py` or other Mu scripts) as plaintext pointer files.
  - Avoid running `pre-commit run --all-files` directly on Windows, as Ruff will parse these symlink text files as invalid Python scripts and attempt to reformat them.
  - Run `pre-commit run` only on staged files before committing.

### 1.3 Multi-OS Architecture & Cross-Platform Integrity

OpenUTV is a cross-platform desktop application targeting **macOS (Apple Silicon & Intel)**, **Windows (x64 MSVC)**, and **Linux (Ubuntu/glibc)**.

- **Universal Core Fixes**:
  - When fixing bugs or adding features (e.g. media loading, session serialization, OpenGL pipeline, shader compilation, UI event dispatch, menu synchronization), changes must resolve the root cause cleanly across all operating systems.
  - Never apply superficial OS-specific band-aids to core shared modules (`src/lib/ip`, `src/lib/app`, `src/lib/image`, etc.) when the defect is architectural.
- **Strict Isolation of Platform-Specific Behavior**:
  - If platform-specific functionality is strictly required (e.g. Apple event loops, Windows registry probing, POSIX signal handling, X11/Wayland display handling), it **MUST** be explicitly isolated behind platform preprocessor guards:
    - C++ preprocessor: `#ifdef PLATFORM_DARWIN`, `#ifdef PLATFORM_WINDOWS`, `#ifdef PLATFORM_LINUX`, or Qt macros `#if defined(Q_OS_MACOS)`, `#if defined(Q_OS_WIN)`, `#if defined(Q_OS_LINUX)`.
    - CMake build logic: `IF(APPLE)`, `IF(RV_TARGET_WINDOWS)`, `IF(RV_TARGET_LINUX)`.
    - Build scripts: separate shell/PowerShell blocks or platform conditionals.
  - Never introduce non-standard or platform-bound types (e.g. POSIX `ssize_t`) in shared headers without explicit fallback typedefs for MSVC/Windows (`#if defined(_MSC_VER) ...`).
- **Matrix Validation**:
  - All Pull Requests must build cleanly across the GitHub Actions CI matrix (`macOS`, `Windows`, `Linux`).

### 1.4 Patent-Encumbered Codecs: No x265 / HEVC Encoding in Distributed Binaries

OpenUTV **intentionally does not ship x265 (HEVC encoding)** in any binary we distribute, to avoid redistributing patent-encumbered codec implementations. This is a deliberate policy decision, not a gap to fix.

- **Where it's enforced**: in [`OpenUTV/utv-dependencies`](https://github.com/OpenUTV/utv-dependencies), `ports/openimageio/vcpkg.json` pulls in `libheif` with `"default-features": false`, so neither `libheif` nor OpenImageIO is built with x265 (commit `2845975`).
- **Known consequence**: libheif in the Windows build has no HEVC encoder, so OpenImageIO cannot write HEIC / HEIF (`.heic`, `.heif`, `.hif`) there. HEIC **reading** works (the Windows dependencies include the `libde265` decoder), and AVIF writing (AV1) is unaffected.
- **Do not**:
  - add x265, HEVC encoder plugins, or `libheif`/OpenImageIO features that pull them in to `utv-dependencies`, the build, or the installers;
  - "fix" HEIC/HEIF write failures by enabling HEVC encoding.
- **The "supercharged" FFmpeg can't provide HEIC encoding**: users get x265 by upgrading to `ffmpeg-full`, but libheif (used by OpenImageIO) only encodes HEVC through its own encoder plugins (x265, kvazaar). Its FFmpeg integration (`WITH_FFMPEG_DECODER`) is decode-only, and `ffmpeg-full` builds link x265 inside `avcodec` rather than as a loadable library. Don't try to route OIIO's HEIC encoding through the user's FFmpeg.
- **How HEIC export works instead** (no x265 shipped by us):
  - `IOoiio` test-encodes HEIC and AVIF when it loads and registers them as read-only if the encoder is missing, so nothing is advertised that cannot be written;
  - **macOS**: `IONSImage` writes HEIC through ImageIO with Apple's encoder (`IOoiio` keeps HEIC read-only on macOS);
  - **Windows**: `IOwic` writes HEIC through WIC with the encoder from Microsoft's "HEIF Image Extensions" and "HEVC Video Extensions" (Microsoft Store). Without them the write fails with a message naming what to install. `IOwic` always advertises Write because the formats cache is made on the build machine;
  - **Linux**: `IOoiio` writes HEIC when the user's libheif has an encoder.
- **Still acceptable, not implemented**: HEIC decoding through libheif's FFmpeg decoder plugin, using the user's FFmpeg.
- **macOS and Linux** link Homebrew's OpenImageIO/libheif, which include x265. Those are installed on the user's machine from Homebrew, not redistributed by us.
- Any change to this policy is a legal/licensing decision for the maintainers, not an engineering one.

### 1.5 macOS and Linux Link the User's Homebrew Libraries: No Bundling

`UTV.app` and the Linux build **intentionally do not bundle** Qt, FFmpeg, OpenColorIO, OpenImageIO and the other third-party libraries. They load them from the user's Homebrew. This keeps the download small and keeps us from redistributing other projects' binaries, including patent-encumbered codecs (see 1.4). This is a deliberate decision, not a gap to fix: do not propose bundling the libraries into the app.

- **Known consequence**: Homebrew upgrades libraries independently of UTV. An incompatible upgrade breaks the current release until a new one is built. OpenColorIO 2.5 -> 2.6 did this (#85): OCIO puts its version in every C++ symbol, so `UTV-bin` aborted in dyld before running any code. The same happens in reverse when a user installs a new UTV without upgrading their libraries.
- **How it is handled instead**:
  - the macOS launcher (`src/bin/nsapps/UTV/UTVLauncher.mm`) starts `UTV-bin -version` before the real launch and, if dyld fails, shows which library does not match and the command that fixes it (`brew update && brew upgrade && brew upgrade --cask utv`);
  - `.github/workflows/homebrew-canary.yml` installs the current release from the tap every day with that day's Homebrew, checks that it starts, and opens an issue when it does not;
  - the fix for a break is a new release, which is built against the current libraries.

---

## 2. Architecture: Launching & Runtime Initialization

### 2.1 Windows Launchers (`utv.exe` and the console launcher)

Full reference: [`docs/architecture/windows_runtime_architecture.md`](docs/architecture/windows_runtime_architecture.md).

- A release zip must work when extracted anywhere; `scripts/install.ps1` only adds convenience (OpenUTVDeps install, `<install>\cmd` on `PATH`, shortcuts, *Installed Apps*). Never write `PYTHONHOME`, `QT_PLUGIN_PATH` or dependency directories to the user or system environment.
- `src/bin/apps/rv/UTVLauncherWin.cpp` builds two launchers: `utv.exe` (GUI subsystem, also `rv.exe`) for the viewer, and `utv-cli-launcher.exe` (console subsystem). `cmake/install/post_install_windows.cmake` installs every program in `bin` as `<name>-bin.exe` behind a copy of the console launcher, adds the legacy `rv*` names as launchers, and copies all launchers into `cmd`.
- Command line tools must sit behind the **console** launcher: a GUI-subsystem launcher in front of a console tool loses the exit code in shells and opens a visible console window when the caller has none (the console flashes of #58).
- The launchers find the OpenUTVDeps release pinned in `cmake/openutv-deps-version.txt` (`UTV_DEPS_ROOT` first, then *Installed Apps* entries, `OPENUTV_DEPS_ROOT`, `Program Files`), refuse other releases with a message naming the one to install, set `PATH`/`PYTHONHOME`/Qt variables for their own process only, start the program in a kill-on-close job with `SEM_FAILCRITICALERRORS`, and return its exit code. They never write to the installation directory.
- The viewer starts helper programs (`utvio` thumbnails, `py-interp`) as `<name>-bin.exe` directly: `QTBundle::executableFile()` prefers them.

### 2.2 OpenGL: GPU Driver or Mesa, per Process

- `bin\opengl32.dll` is a forwarder (`src/bin/apps/rv/opengl32/`) with the exports of the Windows `opengl32.dll`. It forwards to `System32\opengl32.dll` (the GPU driver) or, with `UTV_OPENGL=software`, to Mesa llvmpipe from OpenUTVDeps (PySide6's `opengl32sw.dll`).
- The launchers of OpenGL programs set `UTV_OPENGL` from a WGL probe: software when the renderer is "GDI Generic" (no GPU driver: Hyper-V, VirtualBox without 3D, RDP without a GPU) or older than OpenGL 2.1, or when forced with `--software-gl` / `UTV_SOFTWARE_GL=1`. Child processes inherit the decision.
- `utv-bin.exe` and `utvio-bin.exe` export `NvOptimusEnablement` / `AmdPowerXpressRequestHighPerformance` so hybrid-GPU laptops use the discrete GPU.

### 2.3 One OpenGL Implementation per Process (`QT_OPENGL=desktop`)
>
> [!IMPORTANT]
> **Never set `QT_OPENGL=software` on Windows, and never ship Mesa as `bin\opengl32.dll`.**
> With `QT_OPENGL=software`, Qt's `qwindows.dll` loads `opengl32sw.dll` while OpenUTV and GLEW use `opengl32.dll`: two OpenGL implementations in one process, unrelated contexts, and a black viewport.
>
> The launchers set `QT_OPENGL=desktop`, so Qt loads `opengl32.dll` by name and gets the forwarder, like everything else in the process. Select software rendering with `UTV_OPENGL=software`.

### 2.4 Hardened Logging Subsystem (`FileLogger.cpp`)

- OpenUTV uses `spdlog` for file and console logging (`src/lib/base/TwkUtil/FileLogger.cpp`).
- **Crash Prevention**:
  - `spdlog::basic_logger_mt` / `spdlog::details::file_helper::open` throws an unhandled `spdlog_ex` if the target directory does not exist or if user paths contain non-ASCII characters or network redirections.
  - Always pre-create the log directory (`%APPDATA%/OpenUTV/Logs` on Windows) using `QDir().mkpath()` *before* initializing the sink.
  - Always wrap `spdlog` creation in a `try / catch (const std::exception& e)` block, falling back gracefully to console/stderr.
  - Null-guard every call on `m_logger` (`if (m_logger) m_logger->info(...)`).

### 2.5 Native File Dialogs & Sequence Loading

- OpenUTV defaults to native OS file dialogs (`useNativeFileDialog = 1` in `Options.cpp` and fallback `true` in `MuUICommands.cpp`).
  - macOS uses `NSOpenPanel` (Finder).
  - Windows uses `IFileOpenDialog` (Windows Explorer).
- **Directory Loading**:
  - Added **File > Open Directory...** (`Ctrl+Shift+O` / `Cmd+Shift+O`).
  - Selecting directories in the file picker invokes unified sequence unpacking to load all image sequences and media within the folder recursively.

### 2.6 macOS Notarization, Hardened Runtime & Codesigning Order

- When Python wheels are installed via `requirements.txt` into `UTV.app/Contents/lib/python3.15/site-packages`, packages such as `opencolorio` bundle standalone CLI binaries under `PyOpenColorIO/bin/` (e.g. `ociocpuinfo`, `ocioconvert`).
- **Apple Notarization Requirement**: Apple's Notary Service scans *every* Mach-O binary in the entire `.zip` archive. Unsigned CLI binaries or binaries missing a secure timestamp / hardened runtime will cause notarization rejection.
  - OpenUTV only requires the in-process Python C-extension (`import PyOpenColorIO as OCIO`); the standalone CLI binaries are unnecessary inside the GUI application bundle.
  - `build.sh` and `build-and-release.yml` explicitly purge `bin/` directories inside `Contents/lib/**/site-packages/`.
- **Hardened Runtime & Library Validation (`com.apple.security.cs.disable-library-validation`)**:
  - OpenUTV on macOS dynamically links against third-party and Homebrew libraries (such as Qt 6 in `/opt/homebrew`).
  - Under Hardened Runtime (`--options runtime`), macOS dyld will reject loading non-Apple dylibs unless the process holds the `com.apple.security.cs.disable-library-validation` entitlement (defined in `src/bin/nsapps/UTV/entitlements.plist`).
  - **Critical Signing Rule**: ALL executables in `Contents/MacOS` (especially `UTV-bin` and the `UTV` launcher) MUST be signed with `--entitlements "$ENTITLEMENTS"`.
  - Any generic sweep to sign remaining Mach-O binaries in the bundle MUST prune `$APP_PATH/Contents/MacOS` (`find ... -path "$APP_PATH/Contents/MacOS" -prune -o ...`) so that `codesign --force` without entitlements NEVER touches or overwrites `UTV-bin`. Overwriting `UTV-bin` without entitlements immediately breaks dyld library loading on user machines with `EXC_CRASH (SIGABRT) / code signature not valid for use in process`.
- **Strict Signing Order**:
  1. Helper apps (`Contents/Helpers/*.app`)
  2. Frameworks (`Contents/Frameworks/*.framework`)
  3. Dynamic libraries and Python C-extensions (`*.dylib`, `*.so`)
  4. PlugIns subcomponents (`Contents/PlugIns`)
  5. Any remaining Mach-O binaries in `Contents` *outside* `Contents/MacOS`
  6. All executables in `Contents/MacOS` (`UTV-bin`, `UTV`) WITH `--entitlements "$ENTITLEMENTS"`
  7. Outer bundle (`UTV.app`) WITH `--entitlements "$ENTITLEMENTS"`

### 2.7 Homebrew Dynamic Link Sanitization & Symlink Normalization

- **Mach-O `LC_ID_DYLIB` Behavior**:
  - macOS linkers (`ld64`/`dyld`) do not record the filename given on the command line; they copy the library's embedded install name (`LC_ID_DYLIB`).
  - Homebrew formulas like OpenJPH (`openjph`) set their `LC_ID_DYLIB` to a versioned path (e.g. `/opt/homebrew/opt/openjph/lib/libopenjph.0.31.dylib`).
  - Whenever Homebrew upgrades the package (e.g. from 0.31 to 0.32), the older dylib file is deleted from the user's system, causing plugins like `mio_ffmpeg.dylib` and `io_htj2k.dylib` to fail loading at runtime (`Library not loaded: libopenjph.0.31.dylib (no such file)`).
- **Automated Normalization (`sanitize_homebrew_links.py`)**:
  - `src/build/sanitize_homebrew_links.py` is invoked during `build.sh` and before codesigning in `build-and-release.yml`.
  - It uses `install_name_tool -change` to rewrite Cellar paths to `/opt/homebrew/opt/...`.
  - For OpenJPH, it automatically maps any versioned link (`libopenjph.*.dylib`) to the unversioned symlink `/opt/homebrew/opt/openjph/lib/libopenjph.dylib`. Because Homebrew always maintains this symlink to the currently installed version, OpenUTV remains compatible across Homebrew updates without crashing.

---

## 3. CI/CD Architecture & Release Workflow

### 3.1 Conventional Commits & Branch Strategy

All contributions to OpenUTV must follow the **Conventional Commits** specification:

```text
<type>(<optional scope>): <description>

[optional body]

[optional footer(s)]
```

- **Supported Types**: `feat`, `fix`, `perf`, `docs`, `build`, `ci`, `test`, `chore`, `style`, `refactor`.
- **Enforcement**:
  - All Pull Requests must use conventional PR titles and commit messages.
  - Automated PR checking is enforced via `.github/workflows/pr-checks.yml` using `commitlint` with configuration in [`.commitlintrc.js`](.commitlintrc.js).
  - Merges to `main` must occur via Pull Requests to ensure clean semantic history and commitlint validation.

### 3.2 Automated Workflows Overview

The main CI/CD workflows:

1. **`pr-checks.yml`** (Pull Requests):
   - Validates PR title and every commit message against Conventional Commits.
   - Executes pre-commit hooks (Python/Ruff, clang-format, cmake-format, markdownlint).
   - Validates build script syntax when code changes occur.
2. **`dev-build.yml`** (Merges to `main`):
   - Triggered on code path changes to `main` (`src/`, `cmake/`, `build.sh`, etc.).
   - Compiles and packages macOS, Windows, and Linux.
   - Applies full Apple Developer ID codesigning and Apple Notary Service notarization.
   - Updates the rolling `dev-build` pre-release tag in-place without generating email notifications to repository watchers.
   - Automatically generates a categorized changelog of commits since the last stable release.
3. **`branch-build.yml`** (Feature Branches):
   - Triggers on pushes to any branch in `OpenUTV/utv` (excluding forks).
   - Builds ad-hoc test binaries for macOS, Windows, and Linux and uploads them as Actions artifacts for QA testing before opening a PR.
4. **`release.yml`** (Production Release):
   - Triggered via `workflow_dispatch`.
   - Execution order: **Lint -> Determine Version -> Build (macOS/Win/Linux) -> Sign & Notarize -> Publish Release**.
   - Generates release checksums (`checksums.sha256`).
   - Automatically generates release notes categorized by Conventional Commit types (`scripts/generate-changelog.sh`).
5. **`publish-packages.yml`** (Triggered on Release Publication):
   - Automatically pushes cask updates to `OpenUTV/homebrew-utv`.
   - Windows has no package-manager packages: `install.ps1` (`irm https://openutv.com/install.ps1 | iex`) installs UTV and the OpenUTVDeps MSI it needs, and the release zip plus the MSI is the manual install. The winget, Scoop and Chocolatey packages were removed; don't add them back without the maintainers deciding to.
6. **`codeql.yml`**:
   - Weekly scheduled CodeQL security scanning for C++ and Python vulnerabilities.

Dependabot PRs (`.github/dependabot.yml`) are reviewed and landed by hand, with the same signed fast-forward as every other PR.

### 3.3 Triggering a Production Release

To trigger a release build using the GitHub CLI:

```bash
gh workflow run release.yml -f create_release=true -f version_override=2026.8
```

Options for `release.yml`:

- `version_override`: Optional custom version (e.g. `2026.8`). If left empty, CI automatically increments the minor version based on the latest git tag.
- `create_release`: Set to `true` to publish the GitHub release and trigger `publish-packages.yml`. Set to `false` for a dry-run test build.
- `platforms`: Choice of `all`, `macos-only`, `windows-only`, or `linux-only`.

### 3.4 Package Manager Secrets & Configuration

The package publishing pipeline requires the following per-service repository secrets:

| Secret | Purpose | Permissions / Scope |
| :--- | :--- | :--- |
| `HOMEBREW_TAP_TOKEN` | Updates `OpenUTV/homebrew-utv` | GitHub PAT with `repo` scope |
| `GH_TOKEN_DEPS_READ` | Accesses private vendor SDKs | GitHub PAT with `repo:read` scope |
| `MACOS_CERTIFICATE` | Developer ID Application certificate (Base64) | Apple Developer Program |
| `MACOS_CERTIFICATE_PWD` | Password for macOS certificate `.p12` | - |
| `APPLE_API_KEY` | App Store Connect API Key (Base64) | Apple Notary Service API |
| `APPLE_API_KEY_ID` | App Store Connect Key ID | Apple Notary Service API |
| `APPLE_API_ISSUER` | App Store Connect Issuer UUID | Apple Notary Service API |

---

## 4. Porting OpenRV Upstream Commits

UTV forked OpenRV at `24d2a67d` (24 Apr 2026) and has diverged a lot since. We still take OpenRV's fixes, but **selectively**: some commits cherry-pick cleanly, some need to be adapted to UTV's code, and many don't apply at all. Never merge or rebase onto `upstream/main` wholesale.

### 4.1 Tracking

- **Marker**: `.github/openrv-reviewed` holds the last OpenRV `main` commit we have triaged.
- **Weekly watch**: `.github/workflows/openrv-upstream-watch.yml` lists the commits since the marker in one open issue ("OpenRV upstream: new commits to review"). It hides `build`/`ci`/`chore`/`docs`/`style`/`test` commits, and its "Already in UTV?" column only finds `cherry picked from commit` lines and SG ticket numbers. It does **not** find fixes UTV made in its own form, so the column being empty proves nothing.
- **History**: #166 is the catch-up from the fork point and the model for how to triage. Later batches are triaged in the watch issue.
- Upstream keeps moving after the issue is generated. Triage up to the current `upstream/main`, not the SHA in the issue.

### 4.2 Fetching (git config gotchas)

The maintainer's git config has `fetch.prunetags=true` and `push.followtags=true`, and the rolling `dev-build` tag moves, so a plain `git fetch origin` fails with "would clobber existing tag". Use:

```bash
git fetch origin '+refs/heads/*:refs/remotes/origin/*'
git fetch --no-tags upstream main      # upstream = AcademySoftwareFoundation/OpenRV
git push --no-follow-tags origin <branch>
```

Do the triage and trial cherry-picks in a separate worktree (`git worktree add --detach <dir> origin/main`) so the main checkout and its build folders aren't touched.

### 4.3 Triage: One Verdict per Commit

List every commit in the range, including the filtered ones (`git log --reverse --no-merges <marker>..upstream/main`), and give each one of these verdicts:

| Verdict | Meaning | Evidence needed |
| --- | --- | --- |
| **Already in UTV** | Same patch, or UTV fixed the same bug its own way | The UTV commit or PR. Check `git patch-id`, the SG ticket (`git log origin/main -i --grep=SG-NNNNN`), and read the code |
| **Port** | `cherry-pick -x` applies and is correct for UTV | It applies to `origin/main` and you read the change against UTV's code. "Applies cleanly" alone is not enough |
| **Port with changes** | The bug exists in UTV but the code around it differs | What has to change, concretely |
| **Not applicable** | The code, platform or feature doesn't exist in UTV, or UTV decided against it | Why (see 4.4) |
| **Needs decision** | Policy, licensing, a new dependency, or testing on hardware we don't have | The decision needed, and who makes it |

Rules of thumb:

- **Read the diff against UTV's code, not just `git apply --check`.** A patch can apply and still be wrong for UTV, or fail to apply and still fix a real UTV bug. Example: OpenRV `b36b9640` applies cleanly but adds a second `VulkanView::event()` override, because UTV already forwards cursor shapes (#170). Another: `00457196` conflicts, and forcing it in would double the drag-zoom speed, because UTV already fixed high-DPI pointers its own way (#124).
- **Reverts and re-lands**: triage the net effect. A commit followed by its revert counts as nothing. Port the final form once.
- **Series**: keep upstream order and note dependencies. A follow-up that doesn't apply often needs an earlier commit we skipped.
- **Prerequisites**: if a commit assumes an upstream refactor we didn't take, it's "Not applicable" or "Port with changes". It is never a reason to drag the refactor in without a decision.

### 4.4 Where UTV Has Diverged

Check these before you call something portable:

- **Build system, CI, Conan, version bumps**: UTV has its own `build.sh`/`build.ps1`, Homebrew-linked macOS/Linux dependencies (1.5), OpenUTVDeps on Windows, and its own workflows. Upstream `build:`/`ci:` commits are normally not applicable. Still look at each one: a fix to shared CMake (e.g. `cmake/macros/`) can apply.
- **Crash reporting**: UTV doesn't use Crashpad. Crashpad commits don't apply.
- **Viewport**: UTV did **not** take OpenRV #1375 (`a8498fdd`, GLView hosting a `QOpenGLWindow`/`GLWindow`). Fixes to `GLWindow` don't apply as written. Check whether the same bug exists in UTV's `GLView` and fix it there if it does.
- **Vulkan and Metal views**: UTV's Vulkan view is a port of an early revision of OpenRV #1319, with upstream hardening and UTV-only fixes merged in #168 and #170. Expect conflicts. Compare behaviour, not lines, and test on NVIDIA, AMD and Intel, on Linux (X11 and Wayland) and Windows.
- **FFmpeg / MovieFFMpeg**: UTV has its own hardware decoding (VideoToolbox, D3D11VA/VAAPI/CUDA), a decoder cap (#167), NotchLC and pixel-format handling. Decode fixes often need adapting to UTV's paths.
- **IOoiio**: UTV test-encodes HEIC/AVIF and registers them read-only when the encoder is missing, and never ships x265 (1.4). Writer changes must keep that.
- **Generated sources**: `about_utv.cpp` is generated in the build tree (#198). Upstream edits to `generate_about_rv.py` or a committed about file have to be redone in UTV's generator.
- **Submodules**: `src/pub`, `src/lib/files/WFObj` and `src/lib/geometry/twkpaint-src` point at the OpenUTV forks (`OpenUTV/openrv-pub`, `openrv-WFObj`, `openrv-annotation`). **Never cherry-pick an upstream submodule pointer bump.** Port the change into the fork first, then bump UTV to the fork's commit. Check what UTV still uses: for example, UTV's `MuMathLinear` still needs pub's bundled Eigen, which upstream removed only after moving `MuMathLinear` to Imath (OpenRV #1399).
- **Naming and branding**: user-visible strings, settings names and paths are UTV's, not RV's. Don't reintroduce "RV" names.
- **Qt**: UTV is on Qt 6.11. Upstream code written for older Qt may have UTV equivalents already.

### 4.5 Porting Mechanics

- **One PR per area** (Vulkan, annotation, FFmpeg, audio, ...), not one PR per commit and not one PR for the whole batch.
- **Keep the original author**: `git cherry-pick -x <sha>` keeps the author and adds `(cherry picked from commit <sha>)`. Keep the author's `Signed-off-by`. Every commit is re-signed by the committer (`git commit -S`). The original GPG signature can't survive.
- **Reword the subject**: upstream `(#NNNN)` becomes `(OpenRV #NNNN)` so GitHub doesn't link it to an unrelated UTV PR or issue. Commitlint caps subjects at **100 characters**; shorten the description if the reword goes over.
- **Strip AI attribution from upstream messages.** Some upstream commits contain `Generated with [Claude Code]` lines or `Co-authored-by: Claude ...` trailers. New UTV commits, PRs, issues and notes must not carry these. Some older commits on `main` do; leave them, because `main` is never rewritten. Delete them while rewording with `git commit --amend -S --cleanup=verbatim -F <file>`. Upstream messages use `### ...` headings, and git's default cleanup deletes every line starting with `#` whenever the message goes through an editor, including `git cherry-pick --continue` after a conflict. Use `--cleanup=verbatim` there too, or rebuild the message from `git log -1 --format=%B <upstream sha>`. Keep human `Co-authored-by` trailers. Before pushing, this must print nothing:

  ```bash
  git log origin/main..HEAD --format=%B | grep -iE 'generated with \[claude|co-authored-by: claude'
  ```

- **Port with changes**: still start from `cherry-pick -x`. Resolve the conflicts, then add a paragraph to the message beginning `UTV:` that says what was adapted and why. If the UTV form is a rewrite rather than an adaptation, write it as a UTV commit with `Based on OpenRV <sha> (OpenRV #NNNN) by <author>.` in the body and a `Co-authored-by:` trailer for the original author.
- **Build and test** on the platforms the change touches before opening the PR. `branch-build.yml` builds all three on every push.
- **Never name or attach client media** in port PRs, issues or commits.

### 4.6 Landing and Bookkeeping

- Land port PRs like every UTV PR: rebase on `main`, re-sign every commit, push the branch, wait for "PR Checks" on the new head, then fast-forward `main` (`git push --no-follow-tags origin HEAD:main`). **Never** use `gh pr merge --rebase` or `--squash` for ports: rebase-merge drops the signatures and squash loses the per-commit authors. Landing one PR moves `main`, so rebase the next one again.
- Record each verdict in the watch issue (or a comment on it), with the PR that ports it.
- When the batch is triaged, set `.github/openrv-reviewed` to the last upstream commit you triaged, in a `chore: mark OpenRV reviewed up to <sha8>` commit. Commits still marked "Needs decision" stay listed in the issue so they aren't lost.
