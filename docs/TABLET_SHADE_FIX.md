# Tablet full-width quick settings / notification shade

## Problem
On `sw600dp` screens LineageOS SystemUI shrinks the notification shade + QS panel
to `416dp` wide (`dimen/notification_panel_width` in `values-sw600dp`), so the
swipe-down panel looked like a phone-width window.

## Cause (verified with aapt2 dump of SystemUI.apk)
dimen/notification_panel_width
   ()            @dimen/match_parent   (16777215px)
   (sw600dp)     416.0dp
   (w650dp-land) 644.0dp

`qs_panel_width` = `@dimen/notification_panel_width`, and
`res/layout/status_bar_expanded.xml` uses it for `qs_frame` and
`notification_stack_scroller`.

## Fix
Static RRO overlay `com.ags2.tabletshade` targeting `com.android.systemui`,
installed at:
  /system/product/overlay/AGS2TabletShade.apk

res/values-sw600dp/dimens.xml and res/values-w650dp-land/dimens.xml:
  <dimen name="notification_panel_width">16777215px</dimen>

## Verify
adb shell cmd overlay list | grep ags2      -> [x] com.ags2.tabletshade
(expand QS) qs_frame bounds = full screen width (1200 portrait, 1920 landscape)

## Revert (remove overlay, then reboot)
adb root; adb remount
adb shell rm /system/product/overlay/AGS2TabletShade.apk
adb reboot

## Rebuild
Sources: AndroidManifest.xml, res/, ks.jks (alias ags2, store/key pass: android)
aapt2 compile --dir res -o compiled.zip
aapt2 link -o unsigned.apk -I framework-res.apk --manifest AndroidManifest.xml compiled.zip
jarsigner -keystore ks.jks -storepass android -keypass android \
  -sigalg SHA256withRSA -digestalg SHA-256 -signedjar AGS2TabletShade.apk unsigned.apk ags2
