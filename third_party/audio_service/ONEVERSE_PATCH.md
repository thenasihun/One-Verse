# audio_service 0.18.19, patched for One Verse

A copy of [audio_service](https://pub.dev/packages/audio_service) 0.18.19
(MIT, see LICENSE), used through `dependency_overrides` in `pubspec.yaml`.

One change, in `android/src/main/java/com/ryanheise/audioservice/AudioService.java`
(`onMediaButtonEvent`): `KEYCODE_MEDIA_PLAY` calls `onPlay()` and
`KEYCODE_MEDIA_PAUSE` calls `onPause()`. Upstream sends both to `click()`,
which toggles, so a car's or Bluetooth remote's "play" paused a recitation
that was playing. Headset clicks (`KEYCODE_HEADSETHOOK`,
`KEYCODE_MEDIA_PLAY_PAUSE`) still toggle.

To go back to upstream: remove the `audio_service` entry under
`dependency_overrides` and delete this folder. Check this patch again before
upgrading audio_service.
