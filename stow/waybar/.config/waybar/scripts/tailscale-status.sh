#!/usr/bin/env bash
set -euo pipefail

if ! command -v tailscale >/dev/null 2>&1 || ! command -v jq >/dev/null 2>&1; then
    printf '{"text":"󰖂 off","class":"disconnected","tooltip":"Headscale Mesh: missing tailscale or jq"}\n'
    exit 0
fi

if ! raw="$(tailscale status --json 2>/dev/null)" || [ -z "$raw" ]; then
    printf '{"text":"󰖂 off","class":"disconnected","tooltip":"Headscale Mesh: Stopped"}\n'
    exit 0
fi

printf '%s' "$raw" | jq -c '
  (.BackendState // "Stopped") as $state
  | if $state == "Running" then
      ([.Peer // {} | to_entries[] | .value]) as $peers
      | ($peers | map(select(.Online == true)) | length) as $online
      | ($peers | length) as $total
      | ($peers | sort_by(.HostName // "" | ascii_downcase)
          | map("• \(.HostName // "unknown") (\(.TailscaleIPs[0] // "?")) \(if .Online then "●" else "○" end)")) as $peer_lines
      | {
          text: "󰖂 \($online)/\($total)",
          class: "connected",
          tooltip: (["Headscale Mesh (Running)", "• \(.Self.HostName // "self") (\(.Self.TailscaleIPs[0] // "?"))"] + $peer_lines | join("\n"))
        }
    else
      {
        text: "󰖂 off",
        class: "disconnected",
        tooltip: "Headscale Mesh: \($state)"
      }
    end
' 2>/dev/null || printf '{"text":"󰖂 off","class":"disconnected","tooltip":"Headscale Mesh: Stopped"}\n'
