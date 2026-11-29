#!/usr/bin/env bash
# Lint + scenario test for Launchpad (needs D:\Games\World of Warcraft\AddonDevTools).
# Not loaded by the game.
set -uo pipefail
here="$(cd "$(dirname "$0")/.." && pwd -W)"
tools="/d/Games/World of Warcraft/AddonDevTools"
"$tools/lint.sh" --known "$(cd "$tools" && pwd -W)/known.txt" \
	--allow-write Launchpad,LaunchpadDB,SLASH_LAUNCHPAD1,SLASH_LAUNCHPAD2,BINDING_HEADER_LAUNCHPAD,BINDING_NAME_LAUNCHPAD_TOGGLE \
	"$here/Launchpad.lua" "$here/Menu.lua" "$here/Setup.lua" "$here/SettingsSearch.lua" "$here/Scan.lua"
powershell -NoProfile -ExecutionPolicy Bypass -File "$(cd "$tools" && pwd -W)/luarun.ps1" -Script "$here/tools/test-launchpad.lua" | grep -E "FAIL|LUA ERROR|^== |ALL PASSED|FAILED"
