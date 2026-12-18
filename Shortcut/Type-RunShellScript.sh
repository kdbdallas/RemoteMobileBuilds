# Folder containing this repository. Change this if you cloned it elsewhere.
RMB_DIR="$HOME/Code/personal/RemoteMobileBuilds"
if ! source "$RMB_DIR/config.sh"; then
  osascript - "$RMB_DIR/config.sh" <<'APPLESCRIPT'
on run argv
  display alert "Failure" message ("Could not load " & item 1 of argv & ". Copy config.example.sh to config.sh and fill it in.") as critical
end run
APPLESCRIPT
  exit 1
fi
iosScript="$RMB_DIR/XcodeRemoteBuild.sh"
androidScript="$RMB_DIR/AndroidRemoteBuild.sh"

# Sends an alert's message as a push notification when desktoppush is
# installed. Callers start it in the background as the alert opens and wait for
# it after the alert closes. The Shortcut runs with a minimal PATH, so common
# install folders are searched too. Output and exit status are ignored so the
# push never changes the result.
sendPush() {
  local PATH="$PATH:$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin"
  command -v desktoppush >/dev/null 2>&1 || return 0
  desktoppush send --certificate "$PUSH_P12" --password "$P12_PASSWORD" \
    --topic com.port21.desktoppush.iOS --broadcast \
    --title "Remote Build" --subtitle "$platform" --body "$1" \
    </dev/null >/dev/null 2>&1
  return 0
}

typeArguments=()
[[ -n "${RMB_REPO_TYPE:-}" ]] && typeArguments=(--type "$RMB_REPO_TYPE")

platform=$(osascript -e 'choose from list {"iOS", "Android"} with prompt "Build Platform" default items {"iOS"}') || exit 0
[[ "$platform" == "false" ]] && exit 0

features=""
unitTests=$(osascript -e 'button returned of (display dialog "Running Unit Tests" buttons {"Yes", "No"} default button "No")') || exit 0
if [[ "$unitTests" == "Yes" ]]; then
  lane="Unit Tests"
  if [[ "$platform" == "iOS" ]]; then
    devices=$(osascript -e 'choose from list {"Not Specified", "Latest", "All"} with prompt "Devices to Run" default items {"Not Specified"}') || exit 0
    [[ "$devices" == "false" ]] && exit 0
    [[ "$devices" == "Not Specified" ]] && devices=""
    branch=$(osascript -e 'text returned of (display dialog "Branch" default answer "" buttons {"Cancel", "Continue"} default button "Continue")') || exit 0
    [[ "$branch" == "Cancel" ]] && exit 0
    buildCommand=(
      "$iosScript"
      "$RMB_IOS_HOST"
      --unitTests
      "${typeArguments[@]}"
      --repo "$RMB_IOS_REPO"
      --branch "$branch"
    )
    [[ -n "$devices" ]] && buildCommand+=(--devices "$devices")
  else
    shortCode=$(osascript - "${RMB_ANDROID_SHORTCODE_DEFAULT:-}" <<'APPLESCRIPT'
on run argv
  text returned of (display dialog "Client Short Code" default answer (item 1 of argv) buttons {"Cancel", "Continue"} default button "Continue")
end run
APPLESCRIPT
) || exit 0
    [[ "$shortCode" == "Cancel" ]] && exit 0
    branch=$(osascript -e 'text returned of (display dialog "Branch" default answer "" buttons {"Cancel", "Continue"} default button "Continue")') || exit 0
    [[ "$branch" == "Cancel" ]] && exit 0
    buildCommand=(
      "$androidScript"
      "$RMB_ANDROID_HOST"
      --unitTests
      "${typeArguments[@]}"
      --repo "$RMB_ANDROID_REPO"
      --branch "$branch"
      --shortCode "$shortCode"
    )
  fi
else
features=""
if [[ "$platform" == "iOS" ]]; then
  appleAccount=$(osascript -e 'button returned of (display dialog "Apple Account" buttons {"Old", "New"} default button "Old")') || exit 0
  branch=$(osascript -e 'text returned of (display dialog "Branch" default answer "" buttons {"Cancel", "Continue"} default button "Continue")') || exit 0
[[ "$branch" == "Cancel" ]] && exit 0
  lane=$(osascript -e 'choose from list {"createAppForBrowserStack", "updateAppForStore", "uploadAppToTestFlight", "createLaunchImages"} with prompt "Lane" default items {"createAppForBrowserStack"}') || exit 0
  [[ "$lane" == "false" ]] && exit 0
  shortCode=$(osascript - "${RMB_IOS_SHORTCODE_DEFAULT:-}" <<'APPLESCRIPT'
on run argv
  text returned of (display dialog "ShortCode" default answer (item 1 of argv) buttons {"Cancel", "Continue"} default button "Continue")
end run
APPLESCRIPT
) || exit 0
  [[ "$shortCode" == "Cancel" ]] && exit 0
  devApis="false"
  if [[ "$lane" == "createAppForBrowserStack" ]]; then
    devApis=$(osascript -e 'button returned of (display dialog "Dev APIs Enabled" buttons {"true", "false"} default button "false")') || exit 0
  fi
  features=$(osascript -e 'text returned of (display dialog "Feature Flags (optional; e.g. featureFlags:BROWSERSTACK)" default answer "" buttons {"Cancel", "Continue"} default button "Continue")') || exit 0
  [[ "$features" == "Cancel" ]] && exit 0
  [[ "$devApis" == "true" ]] && features="${features:+$features }apiDev:true"

  XCODE_REMOTE_KEYCHAIN_PASSWORD=$(security find-generic-password -a "$USER" -s XcodeRemoteBuildKeychain -w 2>/dev/null) || {
    keychainMessage="Could not read the remote Keychain password from the local Keychain (service: XcodeRemoteBuildKeychain)."
    sendPush "$(printf '%s\nFailure' "$keychainMessage")" &
    osascript - "$keychainMessage" <<'APPLESCRIPT'
on run argv
  display alert "Failure" message (item 1 of argv) as critical
end run
APPLESCRIPT
    wait
    exit 1
  }
  export XCODE_REMOTE_KEYCHAIN_PASSWORD
  buildCommand=(
    "$iosScript"
    "$RMB_IOS_HOST"
    "${typeArguments[@]}"
    --repo "$RMB_IOS_REPO"
    --branch "$branch"
    --lane "$lane"
    --shortCode "$shortCode"
  )
  [[ "$appleAccount" == "New" ]] && buildCommand+=(--newApple)
else
  branch=$(osascript -e 'text returned of (display dialog "Branch" default answer "" buttons {"Cancel", "Continue"} default button "Continue")') || exit 0
[[ "$branch" == "Cancel" ]] && exit 0
  buildType=$(osascript -e 'choose from list {"Release", "Debug", "BrowserStack", "Play Store"} with prompt "Build Type" default items {"Release"}') || exit 0
  [[ "$buildType" == "false" ]] && exit 0
  buildPackageDefault="APK"
  [[ "$buildType" == "Play Store" ]] && buildPackageDefault="Bundle"
  buildPackage=$(osascript - "$buildPackageDefault" <<'APPLESCRIPT'
on run argv
  choose from list {"APK", "Bundle"} with prompt "Build Package" default items {item 1 of argv}
end run
APPLESCRIPT
) || exit 0
  [[ "$buildPackage" == "false" ]] && exit 0
  if [[ "$buildType" == "Play Store" && "$buildPackage" != "Bundle" ]]; then
    osascript -e 'display alert "Play Store requires a Bundle" message "Google Play publishing requires an Android App Bundle (.aab)." as critical'
    exit 0
  fi
  devApis=""
  if [[ "$buildType" == "BrowserStack" ]]; then
    devApis=$(osascript -e 'button returned of (display dialog "Dev APIs Enabled" buttons {"true", "false"} default button "false")') || exit 0
  fi
  shortCode=$(osascript - "${RMB_ANDROID_SHORTCODE_DEFAULT:-}" <<'APPLESCRIPT'
on run argv
  text returned of (display dialog "ShortCode" default answer (item 1 of argv) buttons {"Cancel", "Continue"} default button "Continue")
end run
APPLESCRIPT
) || exit 0
  [[ "$shortCode" == "Cancel" ]] && exit 0
  bundleID=""
  if [[ "$buildType" == "Play Store" ]]; then
    bundleID=$(osascript - "com.goeshow.$shortCode" <<'APPLESCRIPT'
on run argv
  text returned of (display dialog "Bundle ID" default answer (item 1 of argv) buttons {"Cancel", "Continue"} default button "Continue")
end run
APPLESCRIPT
) || exit 0
    [[ "$bundleID" == "Cancel" ]] && exit 0
  fi
  features=$(osascript -e 'text returned of (display dialog "Other Feature Flags (optional; space-separated, without -P, e.g. browserstack=true)" default answer "" buttons {"Cancel", "Continue"} default button "Continue")') || exit 0
  [[ "$features" == "Cancel" ]] && exit 0

  buildCommand=(
    "$androidScript"
    "$RMB_ANDROID_HOST"
    "${typeArguments[@]}"
    --repo "$RMB_ANDROID_REPO"
    --branch "$branch"
    --buildType "$buildType"
    --buildPackage "$buildPackage"
    --shortCode "$shortCode"
  )
  [[ "$buildType" == "Play Store" ]] && buildCommand+=(--bundleId "$bundleID")
  [[ "$buildType" == "BrowserStack" ]] && buildCommand+=(--devApis "$devApis")
fi
fi
[[ -n "$features" ]] && buildCommand+=(--features "$features")

output=$("${buildCommand[@]}" 2>&1)
exitStatus=$?

if (( exitStatus == 0 )); then
  if [[ "$unitTests" == "Yes" ]]; then
    successMessage=$(printf 'SUCCESS: Tests Ran\nReport saved to the timestamped Builds folder.')
  elif [[ "$platform" == "Android" && "$buildType" == "Play Store" ]]; then
    successMessage=$(printf '%s\n' "$output" | sed -n -e 's/^PLAY_STORE_RESULT: //p' -e '/^SUCCESS:/p')
    [[ -n "$successMessage" ]] || successMessage=$(printf '%s\n' "$output" | tail -n 12)
  else
    successMessage=$(printf '%s\n' "$output" | grep -E '^(SUCCESS:|REPORT:)' | tail -n 2)
    [[ -n "$successMessage" ]] || successMessage=$(printf '%s\n' "$output" | tail -n 12)
  fi
  sendPush "$(printf '%s\nSuccess' "$successMessage")" &
  osascript - "$successMessage" <<'APPLESCRIPT'
on run argv
  display alert "Success" message (item 1 of argv)
end run
APPLESCRIPT
  wait
  printf '%s\n' "$output"
  exit 0
fi

# Status 3 means the build or report was delivered and only the remote reset
# failed. A failure alert here could get a published release run a second time.
if (( exitStatus == 3 )); then
  warningMessage=$(printf '%s\n' "$output" | sed -n -e 's/^PLAY_STORE_RESULT: //p' -e '/^REPORT:/p' -e '/^WARNING:/p')
  sendPush "$(printf '%s\nDelivered, but Cleanup Failed' "$warningMessage")" &
  osascript - "$warningMessage" <<'APPLESCRIPT'
on run argv
  display alert "Delivered, but Cleanup Failed" message (item 1 of argv) as warning
end run
APPLESCRIPT
  wait
  printf '%s\n' "$output"
  exit "$exitStatus"
fi

label="$platform"
if [[ "$unitTests" == "Yes" ]]; then
  label="Lane: Unit Tests"
elif [[ "$platform" == "iOS" ]]; then
  label="Lane: $lane"
else
  label="Build Type: $buildType"
fi
debug=$(printf '%s\nBranch: %s\n\nLast 12 lines of output:\n%s\n' "$label" "$branch" "$(printf '%s\n' "$output" | tail -n 12)")
sendPush "$(printf '%s\nFailure' "$debug")" &
osascript - "$debug" <<'APPLESCRIPT'
on run argv
  display alert "Failure" message (item 1 of argv) as critical
end run
APPLESCRIPT
wait
printf '%s\n' "$debug"
exit "$exitStatus"
