# Handoff: iPhone Duo support, scene-lifecycle base (2026-12-08)

**Audience:** whoever continues this (owner, Claude, Copilot).

**This document is fork-only.** Leave this commit out of anything offered
upstream.

## Status

| Item | State |
| --- | --- |
| Branch | `feature/iphone-duo-scene`, off upstream `master` `02dc978` |
| Code | 4 commits cherry-picked (`-x`, authorship kept) from upstream PR #730 by Jeongryeol Yu |
| Compiled | Yes: iOS and tvOS simulator Debug builds succeed with Xcode 27.2 (iOS/tvOS 27.2 SDK), no new warnings in the changed files |
| Simulator / device run | **No** |
| Supersedes | `feature/iphone-duo` (`60e4936`), kept for reference only |
| Upstream | #730 is open with no maintainer review; nothing of ours sent upstream |

## Why this branch replaces `feature/iphone-duo`

- Apps built against the iOS 27 SDK must adopt the UIScene life cycle or
  UIKit terminates them at launch (upstream issue #728). Without it the app
  only runs in a 16:9 compatibility window on the Duo's inner display, so a
  resize fix alone never takes effect.
- #730 adopts UIScene and re-fits the stream the same way our `60e4936` did
  (`StreamView -layoutSubviews` re-fits the `AVSampleBufferDisplayLayer` with
  `-getVideoAreaSize`), and also covers what ours left as known gaps: the
  absolute-touch scroll view's zoom and `contentSize`, on-screen controls
  relaid out without animation (a held stick stays under the finger),
  startup labels re-centred, and even-numbered native and safe-area
  resolutions resolved at stream start (the odd 2853 px width behind
  upstream issue #743).
- Of the overlapping open PRs, #729 has no on-screen-controls relayout and no
  resolution fix, and #747 changes far more (tvOS, notched-iPhone control
  layout, an async renderer teardown race). Comparison:
  `~/Documents/Git/moonlight-work/research/DUO_PR_COMPARISON.md`.

## What is in (from #730)

1. `c3e4f70` Adopt the UIScene life cycle (`SceneDelegate`, scene manifest in
   `Limelight-Info.plist`, quick actions moved to the scene).
2. `aa74a88` Lay out the stream and menus again when the display changes
   (layer re-fit, OSC `updateLayout`, labels, host list and tiles, vertical-bar
   opt-out, touches-cancelled releases held controls).
3. `4488239` Create the stream display link from the window scene.
4. `f664b20` Match the full screen and safe area resolutions to the current
   display (special values `-1`/`-2` resolved at stream start, `nativeScale`,
   rounded to even; custom sizes rounded to even).

## Deliberately left out (the rest of #730)

- `aa42f26` AssistiveTouch mouse fix, `acfd980` deliberate exit swipe,
  `2474046` video scaling option (Fit/Fill/Stretch, Core Data model v1.11).
  Unrelated to the Duo. Video scaling does not remove Sunshine's letterbox:
  the bars are in the encoded frame.

## Known gaps

- **Stats overlay width:** only its centre is reset on resize; the width goes
  stale until the next stats update (about a second).
- **Sentinel values:** width/height now hold `-1`/`-2` for the "match display"
  options. Every reader of `TemporarySettings.width/height` must resolve them;
  grep after any merge.
- **`appDelegate.window`** is never set by `SceneDelegate`; no iOS reader was
  found, re-check after merges.
- **tvOS** keeps the app life cycle. Whether the tvOS 27 SDK also requires
  scenes is unverified (#719 and #746 claim it).
- `fix/even-stream-resolution` was dropped: `f664b20` covers the same
  rounding.

## Verification still owed (in order)

1. iPhone Duo simulator: app launches (scene life cycle), fills the inner
   display edge to edge (no 16:9 window).
2. Start a stream folded, unfold, fold again: video centred and aspect-fit,
   controls (Full, Simple, Off, auto with a controller) move and stay
   tappable, a held stick is released or stays under the finger.
3. Absolute touch: at zoom 1, while zoomed, after zooming back out.
4. "Full screen" and "safe area" resolutions on both displays: even sizes in
   the Sunshine log, and the inner-display stream connects (issue #743).
5. Home-screen quick action opens the right PC.
6. Regression: non-Duo iPhone, iPad (rotation and windowing), Apple TV.

## Repo housekeeping

- Remotes: `origin` = fork `AdmiralTolwyn/moonlight-ios`, `upstream` =
  `moonlight-stream/moonlight-ios` (push disabled locally). Fetch a PR with
  `git fetch upstream pull/<N>/head:pr-<N>`.
- Actions are disabled on the fork, so pushes start no hosted CI.
- Local builds: Xcode 27.2, `xcodebuild -scheme Moonlight -sdk iphonesimulator`
  and `-scheme "Moonlight TV" -sdk appletvsimulator`, logs under
  `~/Documents/Git/moonlight-work/build/`.
