#!/bin/bash
# Ad-hoc signs the app so its app group travels inside the IPA.
# SideStore reads the group from this signature, registers it, then signs again with your Apple ID.
# Usage: sign_app_group.sh <path-to-app>
set -euo pipefail
app="$1"
entitlements=Support/AppGroup.entitlements
widget="$app/PlugIns/PulseJarWidget.appex"

# Inside out: the app's signature covers the widget's.
for bundle in "$widget" "$app"; do
  codesign --force --sign - --entitlements "$entitlements" "$bundle"
  codesign --display --entitlements - --xml "$bundle" | grep -q "group.com.personal.pulsejar.shared"
done
codesign --verify --deep --strict "$app"
echo "Signed $app with its app group"
