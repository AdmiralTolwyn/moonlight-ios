# Handoff: iPhone Duo support (2026-12-08)

**Audience:** whoever continues this (owner, Claude, Copilot). Read it all
before touching code: the patch is deliberately small, and most of what the
owner's Flutter apps needed for the Duo does not apply here.

## Status

| Item | State |
| --- | --- |
| Code change | Done, commit `60e4936` on `feature/iphone-duo` |
| Compiled | **No.** Written and committed without Xcode |
| Simulator / device run | **No** |
| GitHub fork | `AdmiralTolwyn/moonlight-ios` is `origin`, upstream is `upstream`. Hosted CI (Actions) is disabled on the fork |
| Upstream PR | Not opened, not planned until verified |

Base: upstream `master` at `02dc978` ("Switch to GitHub Actions").

**This document is fork-only.** Before any upstream PR, leave this commit out
(branch from the code commit or drop it in the PR branch). Upstream gets the
code commit only.

## The one Duo bug this fixes

Moonlight sizes three things once, at stream start, from the view bounds:

- the `AVSampleBufferDisplayLayer` (`VideoDecoderRenderer -reinitializeDisplayLayer`)
- `StreamView` / the absolute-touch `UIScrollView` (fixed frame, no autoresizing)
- the on-screen controls' `_controlArea` (`OnScreenControls -initWithView:`)

On regular iPhones the app is landscape-only (`Limelight-Info.plist`), so the
stream view never changes size and this never mattered. On iPhone Duo, folding
or unfolding moves the app between displays mid-stream. Landscape sizes, as
measured on the Duo simulator in another project: outer **678x466**, inner
**951x669** pt. Without the fix the picture stays at the old size and
position, and the controls stay in the old area.

## What changed (4 files, +56/-12, plain UIKit)

- `StreamFrameViewController.m`: `_streamView` and `_scrollView` get
  `FlexibleWidth | FlexibleHeight` autoresizing.
- `StreamView.m`: new `-layoutSubviews`. On a size change only (guarded by
  `lastLayoutSize`) it re-fits any `AVSampleBufferDisplayLayer` sublayer with
  `-getVideoAreaSize` (the same aspect-fit math as the renderer and touch
  mapping), with implicit animations disabled, then calls `[onScreenControls relayout]`.
- `OnScreenControls.h/.m`: the control-area calculation moved out of `init`
  into `-updateControlArea` (no behaviour change); new public `-relayout`
  recomputes it and redraws if visible. The draw methods already recompute
  frames from `_controlArea`, so redrawing is enough.

Touch mapping (`-adjustCoordinatesForVideoArea:`) already reads `self.bounds`
on every event, so it follows the resize with no change.

On-screen controls are forced off in absolute touch mode
(`StreamView -setupStreamView:`), so the scroll view's zoom transform never
reaches `_controlArea`.

## Effect on other devices

Expected to be none, but two assumptions are unverified:

- **The autoresizing mask is new on every device.** `_streamView` is created
  from `self.view.frame` in `viewDidLoad`. If that frame ever differs from the
  final laid-out size, the stream view now follows the final size where it
  used to keep the `viewDidLoad` size. That would be a fix, but it is a change;
  step 7 checks it.
- **iPad windowing.** The plist sets `UIRequiresFullScreen`, which Apple
  deprecated with iPadOS 26 and said will eventually be ignored. If an iPad
  build against the iOS 27.1 SDK gets a resizable window, this code path runs
  on iPad too. Step 7 checks it.

tvOS compiles the new `-layoutSubviews` (the `relayout` call is
`#if !TARGET_OS_TV`); its view never resizes.

## Why this is so much smaller than the Flutter apps

The owner's Flutter apps needed a native bridge (iOS 27.1 `verticalBarEdge`,
`edgeInsets(for: .bar(...))`, reserved regions, `UIHingeInteraction`) to draw
their own vertical bar. Moonlight uses `UINavigationController`, which UIKit
fills into the Duo's side strip automatically, and the stream screen hides the
navigation bar. **No iOS 27.1 API is used, so no
`#if canImport(UIKit, _version: 9127.0.85)` gating.**

## Verification still owed (in order)

1. Build `Moonlight.xcodeproj` with the iOS 27.1 SDK (iOS and tvOS targets),
   with no new warnings.
2. iPhone Duo simulator, relative touch mode, Full on-screen controls:
   start a stream folded, unfold, fold again. Video stays centred and
   aspect-fit; controls move into the new area (they slide for ~0.25 s, see
   gaps); taps land correctly once they settle.
3. Repeat with OSC Simple, Off, and a game controller connected (auto levels).
4. Absolute touch mode: same as step 2 at zoom 1 having never zoomed, while
   zoomed, and after zooming in and back out to 1 (see gaps).
5. Stats overlay on: it re-centres on every stats update (about once a
   second); confirm it settles after a fold.
6. Partially fold the inner display mid-stream: the size should not change, so
   nothing should happen.
7. Regression check on a non-Duo iPhone and an iPad: no visible change at
   stream start. On iPad, also try to resize the window (Stage Manager /
   windowing) mid-stream; if it resizes, the video and controls should follow.

## Known gaps (not fixed, on purpose)

- **Absolute touch mode after any zoom:** nothing in
  `StreamFrameViewController` sets the scroll view's `contentSize`; UIScrollView
  only updates it while zooming. After a zoom (even back to scale 1), it keeps
  the old display's size, so after folding from inner to outer you can
  two-finger-pan into empty black space. While still zoomed, autoresizing a
  subview with a non-identity transform may also land oddly. Likely fix if
  step 4 shows it: on a size change, `setZoomScale:1` and reset `contentSize`
  to the new bounds.
- **On-screen controls animate to their new place.** `relayout` runs outside
  the `CATransaction` that disables actions, and the control layers have no
  backing view, so each frame change animates for about 0.25 s. Hit-testing
  uses `presentationLayer`, so taps in that window hit the in-between
  positions, and a stick held during a fold gets a new centre under the
  finger. Cosmetic; wrap `relayout` in the same transaction if it bothers.
- **One-off overlay messages:** without the stats overlay, a connection
  warning is laid out once and keeps the old centre and width after a fold
  until the next message.
- **Startup labels:** the spinner, stage label and tip label are centred once.
  Folding while the stream is still connecting leaves them off-centre (cosmetic).
- **Resolution presets:** "native"/"safe area" sizes come from the window when
  Settings opens, so they reflect whichever display was active then.

## Deliberately excluded

- Tabletop mode (video on the top half when half-folded) and any hinge/fold handling
- Moving controls out of the side strip or around occlusion regions. Video
  under the strip/camera works like the notch on other iPhones; the existing
  safe-area resolution option covers it.
- New resolution presets for the Duo displays
- Any iOS 27.1 API

## Repo housekeeping

- Blobless clone (`--filter=blob:none`): full history, old file versions
  fetched on demand. Submodules initialised.
- Remotes: `origin` = fork, `upstream` = `moonlight-stream/moonlight-ios`.
  Sync with `git fetch upstream && git rebase upstream/master` on a feature
  branch; keep the fork's `master` equal to upstream's.
- `.github/workflows/ci.yml` runs on every push. Actions are disabled on the
  fork so pushes start no hosted CI; re-enable only on purpose.
- The fix is generic (any mid-stream resize), so it may be worth offering
  upstream once steps 1-7 pass (without this document, see above).
