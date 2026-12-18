# Known view ids

Ids and labels that mark short-video and Stories screens in the watched apps. This is a list of facts for writing `rules.json`, not a rule file: an id only goes into `rules.json` after it has been seen on a real phone.

Ids are given without the `<package>:id/` prefix. X (Jetpack Compose) exposes test tags as bare resource ids with no prefix at all, and `Detector` accepts both forms.

**Status**

- **checked**: seen in a dump on our Pixel 7 Pro (Android 17), app version given. Used in `rules.json`.
- **reported**: named by another open-source blocker (source column), not yet seen by us. Worth checking first when a checked id stops working.

How to check an id: open the screen, run `adb shell uiautomator dump`, then pull the XML file. Pause any playing video first, because the dump waits for the screen to settle. Do not dump while testing covers: `uiautomator` suspends other accessibility services for the duration, so Slowth's overlays disappear.

## YouTube (`com.google.android.youtube`)

| Id or label | What it is | Status | Source |
| --- | --- | --- | --- |
| desc `Shorts` in `pivot_bar` | Shorts tab, no view id | checked 21.50.522 | |
| `reel_recycler` | Shorts player list | in rules; reported 21.45.82 | AdultContentBlocker, Curbox |
| `reel_player_page_container` | Shorts player page | in rules; reported 21.45.82 | AdultContentBlocker, Glance |
| `reel_watch_player` | Shorts player | in rules; reported 21.45.82 | AdultContentBlocker, Glance |
| `reel_watch_fragment_root` | Shorts fragment root | reported 21.45.82 | AdultContentBlocker, Glance, Zenith |
| `reel_player_page_view`, `reel_watch_pager`, `reel_watch_fragment_container`, `reel_video_player`, `reel_player_underlay`, `shorts_video_pager`, `shorts_player`, `shorts_container` | Older or alternative Shorts player ids | reported | Glance, Zenith, Mindful |
| `reel_time_bar` | Seen on Home and its feed, not a Shorts screen: must **not** block | reported 21.45.82 | AdultContentBlocker |

## Instagram (`com.instagram.android`)

| Id or label | What it is | Status | Source |
| --- | --- | --- | --- |
| `clips_tab` | Reels tab in the bottom bar | checked 459.0.0.47.68 | also Glance, Zenith |
| `reels_tray_container` | Stories tray at the top of Home | checked 459.0.0.47.68 | |
| `clips_viewer_view_pager` | Reels player | in rules; reported | Curbox, Glance, Zenith |
| `clips_viewer_container` | Reels player | in rules; reported | Glance |
| `clips_view_pager`, `clips_viewer_fragment_container`, `clips_viewer_pager` | Reels player, other builds | reported | Glance, Zenith |
| `clips_item_overlay_component`, `clips_ufi_component`, `clips_caption_component`, `clips_author_username` | Controls on a Reel | reported | Curbox |
| `clips_sent_by`, `reel_viewer_message_composer`, `reply_bar_container_scroll_view` | Reel opened from a DM | reported | Glance, Curbox |
| `reel_viewer_root`, `reel_viewer_media_container` | Stories viewer (Instagram calls Stories "reel") | in rules | |
| `feed_tab`, `search_tab`, `direct_tab`, `profile_tab_layout` | Other tabs: must **not** block | reported | Glance |

## Facebook (`com.facebook.katana`)

Facebook removes view ids ("(name removed)"), so labels and shapes are the only handle. Nothing here is checked yet.

| Id or label | What it is | Status | Source |
| --- | --- | --- | --- |
| desc `Reel`, `Reel by <name>`, full width and ≥ 1.65 × taller than wide | Reels player (English UI only) | reported 588.0.0.42.55 | AdultContentBlocker |
| `fb_shorts_viewer_fragment`, `fb_shorts_viewer_page`, `fb_shorts_video_container`, `fb_shorts_container` | Reels player, older builds | reported | Glance |
| tab labels `Reels`, `Video`, `Watch` | Reels tab | reported | Glance |

## X (`com.twitter.android`)

X 12.x is Jetpack Compose. Bare test tags stand in for view ids.

| Id or label | What it is | Status | Source |
| --- | --- | --- | --- |
| `ImmersiveVideo` | Swipeable video viewer, about 90% of the screen | checked 12.52.0 | |
| `VideoTab` | Container of the video viewer | checked 12.52.0 | |
| `MainLanding`, `scaffold_home_tabbed`, `timeline_post` | Home timeline: must **not** block | checked 12.52.0 | |
| desc `Video` | Inline video in a post on the timeline: must **not** block | checked 12.52.0 | |

There is no video tab in the bottom bar (Home, Explore, Grok, Notifications, Messages), so nothing is covered.

## Snapchat (`com.snapchat.android`)

Most ids are obfuscated (`0_resource_name_obfuscated`). The ones below survive.

| Id or label | What it is | Status | Source |
| --- | --- | --- | --- |
| `ngs_spotlight_icon_container` (desc `Spotlight`) | Spotlight tab | checked 14.37.0.56 | |
| `ngs_community_icon_container` (desc `Stories`) | Stories tab | checked 14.37.0.56 | |
| `ngs_map_icon_container`, `ngs_chat_icon_container`, `ngs_camera_icon_container` | Other tabs | checked 14.37.0.56 | |
| `spotlight_container` | Spotlight feed, full screen; absent from Camera, Chat, Stories, Map | checked 14.37.0.56; reported 14.32.0.54 | AdultContentBlocker, Curbox |
| `opera_viewer` | Full-screen viewer for Spotlight, Stories **and private Snaps**: must not be used alone | checked 14.37.0.56 | |
| `favorite` | Like button on a Spotlight video | checked 14.37.0.56 | Curbox |
| `df_large_story` | Discover tiles on the Stories tab | checked 14.37.0.56 | |
| `camera_page` | Camera | checked 14.37.0.56 | |
| `spotlight_player`, `spotlight_fullscreen`, `spotlight_story_player`, `spotlight_swipe_layer`, `spotlight_video`, `spotlight_fragment` | Spotlight player, other builds | reported | Glance |

Limits: a cover only stops taps. Swiping sideways from the camera still opens the Stories tab, and Slowth leaves the story viewer alone because `opera_viewer` also shows private Snaps. Spotlight is caught either way: when `spotlight_container` appears, Slowth presses Back.

## TikTok (`com.zhiliaoapp.musically`)

Most ids are short obfuscated names (`q47`, `ls6`) that change between builds. The ones below are readable and look stable.

| Id or label | What it is | Status | Source |
| --- | --- | --- | --- |
| `view_pager_layout_wrapper` | Vertical video feed above the tab bar, [0,0,1080,2148]: For You, Following and the viewer opened from search results | checked 48.2.4 | |
| `viewpager_container` | Feed container. On Friends it is the only handle on the feed, [0,581,1080,2277], and runs under the tab bar; it also wraps the story viewer | checked 48.2.4 | |
| `q47` | Bottom tab bar, [0,2148,1080,2277]. Obfuscated, so it may change; the Friends rule uses it as `aboveViewId` | checked 48.2.4 | |
| `vp_story_immersive_feed`, `vp_story_collection` | Story viewer (from the Friends or Inbox tray) | checked 48.2.4 | |
| desc `storyringhas_consumed_story_…`, `storyringhas_unconsumed_story_…` | Avatar with a story in the Friends and Inbox trays | checked 48.2.4 | |
| `viewpager` | Three nested pagers: the outer two reach the bottom tabs, so the id alone is not enough | checked 48.2.4 | |
| `long_press_layout` (desc `Video`), `player_view`, `video_container_area` | One video in the feed | checked 48.2.4 | |
| desc `Home`, `Friends`, `Create`, `Inbox`, `Profile` | Bottom tabs, no readable ids | checked 48.2.4 | |

Videos opened from messages are not checked yet. `com.ss.android.ugc.trill` (the build for some Asian countries) gets the same rule unchecked.

## Sources

All GPL-3.0 except where noted; only id names were taken, no code.

- AdultContentBlocker: `docs/ANDROID_SHORT_VIDEO_2026-11-23.md` in github.com/hamzabinjehad/AdultContentBlocker (no license file; readings from a Galaxy S21 FE)
- Curbox: `ReelAppConfig.kt` in github.com/curbox-app/curbox-android
- Glance: `docs/DETECTION.md` in github.com/danish-119/glance (cites Scrollhalt and ReelGuard)
- Mindful: `ShortsPlatformManager.kt` in github.com/akaMrNagar/Mindful (GPL-2.0)
- Zenith: `ReelsShieldController.kt` in github.com/1372Slash/Zenith

Read on 2026-12-18.
