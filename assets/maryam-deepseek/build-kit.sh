#!/usr/bin/env bash
set -e
mkdir -p maryam-brand-kit && cd maryam-brand-kit

cat > logo-mark.svg <<'EOF'
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 32 32" fill="none">
  <path d="M7 25 V9 Q11.5 22 16 22 Q20.5 22 25 9 V25" stroke="#4B3FD6" stroke-width="2.6" stroke-linecap="round" stroke-linejoin="round"/>
  <circle cx="25" cy="8" r="2.3" fill="#E58AA8"/>
</svg>
EOF

cat > logo-mark-dark.svg <<'EOF'
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 32 32" fill="none">
  <path d="M7 25 V9 Q11.5 22 16 22 Q20.5 22 25 9 V25" stroke="#8B7FFF" stroke-width="2.6" stroke-linecap="round" stroke-linejoin="round"/>
  <circle cx="25" cy="8" r="2.3" fill="#F2A6BE"/>
</svg>
EOF

cat > logo-horizontal.svg <<'EOF'
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 148 32" fill="none">
  <path d="M7 25 V9 Q11.5 22 16 22 Q20.5 22 25 9 V25" stroke="#4B3FD6" stroke-width="2.6" stroke-linecap="round" stroke-linejoin="round"/>
  <circle cx="25" cy="8" r="2.3" fill="#E58AA8"/>
  <text x="38" y="22.5" font-family="Inter, Manrope, system-ui, sans-serif" font-size="18" font-weight="600" letter-spacing="-0.2" fill="#16131A">Maryam</text>
</svg>
EOF

cat > logo-horizontal-dark.svg <<'EOF'
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 148 32" fill="none">
  <path d="M7 25 V9 Q11.5 22 16 22 Q20.5 22 25 9 V25" stroke="#8B7FFF" stroke-width="2.6" stroke-linecap="round" stroke-linejoin="round"/>
  <circle cx="25" cy="8" r="2.3" fill="#F2A6BE"/>
  <text x="38" y="22.5" font-family="Inter, Manrope, system-ui, sans-serif" font-size="18" font-weight="600" letter-spacing="-0.2" fill="#EFEDF2">Maryam</text>
</svg>
EOF

cat > favicon.svg <<'EOF'
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 32 32">
  <style>
    .bg{fill:#4B3FD6}.fg{stroke:#FFF}.dot{fill:#E58AA8}
    @media(prefers-color-scheme:dark){.bg{fill:#17161C}.fg{stroke:#8B7FFF}.dot{fill:#F2A6BE}}
  </style>
  <rect class="bg" width="32" height="32" rx="7"/>
  <path class="fg" d="M7 25 V9 Q11.5 22 16 22 Q20.5 22 25 9 V25" fill="none" stroke-width="2.6" stroke-linecap="round" stroke-linejoin="round"/>
  <circle class="dot" cx="25" cy="8" r="2.3"/>
</svg>
EOF

cat > site.webmanifest <<'EOF'
{"name":"Maryam","short_name":"Maryam","description":"Metadata-driven data warehouses.","start_url":"/","display":"standalone","background_color":"#FBF9FA","theme_color":"#4B3FD6","icons":[{"src":"/favicon.svg","sizes":"any","type":"image/svg+xml"},{"src":"/favicon-32.png","sizes":"32x32","type":"image/png"},{"src":"/apple-touch-icon.png","sizes":"180x180","type":"image/png"}]}
EOF

cat > tokens.css <<'EOF'
:root,[data-theme="light"]{--bg:#FBF9FA;--surface:#FFFFFF;--surface-2:#F4F0F2;--border:#E8E2E6;--text:#16131A;--text-muted:#5E5868;--primary:#4B3FD6;--primary-hover:#3A2FB8;--primary-contrast:#FFFFFF;--accent:#E58AA8;--accent-strong:#C9668A;--accent-hover:#D97A9A;--accent-contrast:#2A0E18;--flow:#1F9E8F;--layer-raw:#8A90A6;--layer-staging:var(--flow);--layer-mart:var(--primary);--layer-live:var(--accent);--warning:#C98A00;--danger:#C4342B;--shadow:0 1px 2px rgba(22,19,26,.06),0 4px 12px rgba(22,19,26,.05);--radius-card:8px;--radius-btn:6px;--radius-input:4px}
[data-theme="dark"]{--bg:#0F0E12;--surface:#17161C;--surface-2:#1F1D25;--border:#2C2933;--text:#EFEDF2;--text-muted:#9C96A8;--primary:#8B7FFF;--primary-hover:#A79CFF;--primary-contrast:#0F0E12;--accent:#F2A6BE;--accent-strong:#FFC2D4;--accent-hover:#F7B8CD;--accent-contrast:#2A0E18;--flow:#3FD1BE;--layer-raw:#6B7288;--warning:#F0B429;--danger:#FF6B5E;--shadow:0 1px 2px rgba(0,0,0,.4),0 4px 16px rgba(0,0,0,.35)}
EOF

# Optional PNG rasterization (skip silently if rsvg-convert absent)
if command -v rsvg-convert >/dev/null 2>&1; then
  rsvg-convert -w 16 favicon.svg -o favicon-16.png
  rsvg-convert -w 32 favicon.svg -o favicon-32.png
  rsvg-convert -w 180 favicon.svg -o apple-touch-icon.png
  echo "PNG icons generated."
else
  echo "rsvg-convert not found; skipping PNG icons (brew install librsvg)."
fi

cd ..
zip -r maryam-brand-kit.zip maryam-brand-kit >/dev/null
echo "Created maryam-brand-kit.zip"