#!/bin/bash
set -euo pipefail

version='1.0.0'
sha256_arm64='d6d9b98bed599a12ad5305226843a14a5317db2f50d36b9f2b06675f224161e1'
sha256_amd64='ffe4271c0dcb9c159cdc4ac59620f4384021f0ab1da7c86167c7efe287b1610d'
releases='https://github.com/Siriusrry/cpa-assets/releases/download'

name=codex-login-helper
label="io.github.siriusrry.$name"
port=1455

fail() {
	echo "$*" >&2
	exit 1
}

usage() {
	fail "Usage: bash -s -- https://cpa.example.com | --uninstall"
}

loaded() {
	launchctl print "$domain/$label" >/dev/null 2>&1
}

stop() {
	loaded || return 0
	launchctl bootout "$domain/$label" 2>/dev/null || true
	local i
	for ((i = 0; i < 40; i++)); do
		loaded || return 0
		sleep 0.25
	done
	fail "The running helper did not stop."
}

install_helper() {
	local cpa=${1%/} arch=amd64 sum=$sha256_amd64 archive i
	[[ $cpa =~ ^https://[A-Za-z0-9.-]+(:[0-9]+)?$ ]] || usage
	# uname reports Intel in a Rosetta terminal; this does not.
	if [[ $(sysctl -n hw.optional.arm64 2>/dev/null || true) == 1 ]]; then
		arch=arm64 sum=$sha256_arm64
	fi
	archive="${name}_${version}_darwin_$arch.tar.gz"

	tmp=$(mktemp -d)
	trap 'rm -rf "$tmp"' EXIT
	curl -fsSL --retry 3 -o "$tmp/$archive" "$releases/$name/v$version/$archive" || fail "Download failed."
	[[ $(shasum -a 256 "$tmp/$archive" | cut -d' ' -f1) == "$sum" ]] || fail "The download does not match its checksum."
	tar -xzf "$tmp/$archive" -C "$tmp" "$name"
	[[ $("$tmp/$name" -version) == "$name $version" ]] || fail "The downloaded program does not run on this Mac."

	mkdir -p "$dir" "${plist%/*}" "${log%/*}"
	cat >"$tmp/agent.plist" <<-EOF
		<?xml version="1.0" encoding="UTF-8"?>
		<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
		<plist version="1.0">
		<dict>
			<key>Label</key><string>$label</string>
			<key>ProgramArguments</key>
			<array>
				<string>$dir/$name</string>
				<string>-cpa</string>
				<string>$cpa</string>
			</array>
			<key>RunAtLoad</key><true/>
			<key>KeepAlive</key><true/>
			<key>ProcessType</key><string>Background</string>
			<key>StandardErrorPath</key><string>$log</string>
		</dict>
		</plist>
	EOF
	plutil -lint -s "$tmp/agent.plist"
	stop
	mv -f "$tmp/$name" "$dir/$name"
	mv -f "$tmp/agent.plist" "$plist"
	launchctl bootstrap "$domain" "$plist" || fail "macOS did not accept the login item. Run this in a Terminal window on the Mac itself."

	for ((i = 0; i < 40; i++)); do
		if [[ $(curl -s -m 2 --noproxy '*' "http://127.0.0.1:$port/" || true) == "$name $version" ]]; then
			echo "$name $version is installed and running."
			return
		fi
		sleep 0.25
	done
	if [[ $(launchctl print "$domain/$label" 2>/dev/null || true) == *'state = running'* ]]; then
		echo "$name $version is installed. Another program is using port $port; the helper takes over once it is free."
		return
	fi
	fail "$name $version is installed but did not start. Allow it in System Settings > General > Login Items & Extensions. Log: $log"
}

uninstall_helper() {
	stop
	rm -f "$plist" "$log"
	rm -rf "$dir"
	local path left=''
	for path in "$plist" "$log" "$dir"; do
		[[ ! -e $path ]] || left+="  $path"$'\n'
	done
	if loaded; then left+="  login item $label"$'\n'; fi
	if pgrep -f "$dir/$name" >/dev/null; then left+="  a running process"$'\n'; fi
	[[ -z $left ]] || fail "Not removed:"$'\n'"$left"
	echo "$name is removed. Nothing is left."
}

# Called on the last line, so a download that breaks off runs nothing.
main() {
	[[ $(uname) == Darwin ]] || fail "This runs on macOS only."
	[[ $(id -u) != 0 ]] || fail "Run this without sudo."
	[[ -d ${HOME:-} ]] || fail "HOME is not set."
	domain="gui/$(id -u)"
	dir="$HOME/Library/Application Support/$name"
	plist="$HOME/Library/LaunchAgents/$label.plist"
	log="$HOME/Library/Logs/$name.log"
	[[ $# == 1 ]] || usage
	if [[ $1 == --uninstall ]]; then uninstall_helper; else install_helper "$1"; fi
}

main "$@"
