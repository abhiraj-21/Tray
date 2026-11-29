#!/bin/bash
# Source this file (". Scripts/use_compatible_sdk.sh") before `swift build` / `swift run`.
#
# With only the Command Line Tools installed (no Xcode), the newest macOS SDK can declare
# SwiftUI macros (e.g. @State) whose compiler plugin ships only inside Xcode. In that case this
# script points SDKROOT at the newest installed SDK that doesn't need the plugin.
# With full Xcode installed, or if SDKROOT is already set, it does nothing.

if [[ -n "${SDKROOT:-}" ]]; then
    return 0 2>/dev/null || exit 0
fi

_dev_dir="$(xcode-select -p 2>/dev/null)"
if [[ "$_dev_dir" == *"Xcode"*".app"* ]]; then
    unset _dev_dir
    return 0 2>/dev/null || exit 0
fi

_sdk_dir="$_dev_dir/SDKs"
_candidates=()
for _sdk in "$_sdk_dir"/MacOSX[0-9]*.[0-9]*.sdk; do
    [[ -d "$_sdk" ]] && _candidates+=("$_sdk")
done

# Newest first (version sort), pick the first SDK whose SwiftUI doesn't need the State macro.
for _sdk in $(printf '%s\n' "${_candidates[@]}" | sort -rV); do
    _iface="$(find "$_sdk/System/Library/Frameworks/SwiftUICore.framework" -name 'arm64e-apple-macos.swiftinterface' 2>/dev/null | head -1)"
    if [[ -n "$_iface" ]] && ! grep -q 'type: "StateMacro"' "$_iface"; then
        export SDKROOT="$_sdk"
        echo "Tray: using SDK $(basename "$_sdk") (Command Line Tools only)" >&2
        break
    fi
done
unset _dev_dir _sdk_dir _candidates _sdk _iface
