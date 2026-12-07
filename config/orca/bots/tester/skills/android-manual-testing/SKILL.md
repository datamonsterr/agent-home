---
name: android-manual-testing
description: Manually exercise a published Android test APK on a headless emulator or authorized test device and collect an MP4, screenshots, and relevant test logs.
---

# Android manual testing

Use `qa-environment-setup` first when the target, authorized scope, or account is unclear.

1. Resolve the build, commit, test backend, feature flags, and APK checksum from its release. Use Android SDK `aapt dump badging` for package, activity, API level, and ABIs. Confirm the selected device supports the APK before starting the scenario.
2. Reuse a dedicated test AVD or create one that matches the project's Android CI. For headless use, start it with `-no-window -no-snapshot` and software graphics. If KVM is unavailable, start the emulator with `ANDROID_I_WANT_MY_TCG=yes` and `-accel off` as documented in the [Android Emulator command-line guide](https://developer.android.com/studio/run/emulator-commandline). Record software emulation in the report. Wait for `sys.boot_completed=1`. Target every command with `adb -s SERIAL`.
3. Use `adb exec-out screencap -p` and `uiautomator dump` to inspect each screen. Tap and type with `adb shell input`. For camera scenarios, use the project's camera fixture if available and distinguish simulated camera input from real-device coverage.
4. While performing the steps, run `adb -s "$serial" shell screenrecord --bit-rate 2000000 --time-limit 120 /sdcard/qa-run.mp4` in a separate terminal. Finish with Ctrl-C or let the time limit expire, then pull the file and check that it plays and shows the steps. If the Android encoder fails, use the emulator console's `screenrecord start` and `screenrecord stop` commands to record a WebM on the host. Keep sign-in secrets out of evidence.
5. Log the action, expected result, observed result, and status for each check. Use a test account and test data for flows that write to staging. Preserve any access or environment blocker and identify the portion still unverified. Stop an emulator started for the run when finished.

For apps with video enrollment, inspect the published test release for camera and enrollment flags. The Android E2E workflow uses a generated product clip with the emulator's `-camera-back videofile:PATH` option. The release and CI can use different search timeouts. Report the build tested and the navigation, capture, fallback, details, save, and scan steps actually observed.
