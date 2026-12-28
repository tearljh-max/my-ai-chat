#!/bin/bash
# 새 서버(데비안 12) 안에서 실행: 프로그램 설치 + 단톡방 서버 켜기. 여러 번 실행해도 됨.
set -euo pipefail
BASE="${AICHAT_BASE:-https://tearljh-max.github.io/my-ai-chat}"
IP="${1:?서버 주소가 필요해요}"
[[ "$IP" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "서버 주소가 이상해요"; exit 1; }
HOST="${IP//./-}.sslip.io"
APP="$HOME/aichat/app"; DATA="$HOME/aichat/data"
export DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a
step() { echo "== $1"; }

if [ -z "${AICHAT_TEST:-}" ]; then
  step "보조 메모리"
  if ! sudo /sbin/swapon --show | grep -q /swapfile; then
    [ -f /swapfile ] || sudo fallocate -l 2G /swapfile
    sudo chmod 600 /swapfile; sudo /sbin/mkswap /swapfile >/dev/null; sudo /sbin/swapon /swapfile
    grep -q '^/swapfile' /etc/fstab || echo '/swapfile none swap sw 0 0' | sudo tee -a /etc/fstab >/dev/null
  fi
  step "기본 프로그램"
  sudo apt-get update -qq
  sudo apt-get install -y -qq python3 python3-cryptography curl ca-certificates gnupg unattended-upgrades >/dev/null
  sudo apt-get install -y -qq qrencode >/dev/null || true  # 없으면 QR만 안 나옴
  # 구독으로 쓰는 공식 프로그램. 설치가 안 돼도 열쇠로 쓸 수 있으니 멈추지 않음. 다시 설치하면 새 버전으로 바꿈
  step "지피티 공식 프로그램"
  (
    command -v node >/dev/null || { curl -fsSL https://deb.nodesource.com/setup_22.x | sudo -E bash - >/dev/null; sudo apt-get install -y -qq nodejs >/dev/null; }
    sudo npm install -g --silent --no-fund --no-audit @openai/codex@latest >/dev/null
  ) || echo "  설치하지 못했어요. 지피티는 나중에 다시 해 주세요."
  step "제미나이 공식 프로그램"
  curl -fsSL https://antigravity.google/cli/install.sh | bash >/dev/null || echo "  설치하지 못했어요. 제미나이는 나중에 다시 해 주세요."
  if ! command -v caddy >/dev/null; then
    step "안전한 주소(https) 프로그램"
    curl -fsSL https://dl.cloudsmith.io/public/caddy/stable/gpg.key | sudo gpg --dearmor --yes -o /usr/share/keyrings/caddy-stable-archive-keyring.gpg
    curl -fsSL https://dl.cloudsmith.io/public/caddy/stable/debian.deb.txt | sudo tee /etc/apt/sources.list.d/caddy-stable.list >/dev/null
    sudo apt-get update -qq && sudo apt-get install -y -qq caddy >/dev/null
  fi
fi

step "단톡방 서버"
mkdir -p "$APP" "$DATA"; chmod 700 "$DATA"
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
curl -fsSL "$BASE/server.tar.gz" -o "$TMP/s.tar.gz"
echo "6fec8fdce8da935b7b194e79470d9a2229a36bc1aabb547effce4628b0dc0e2a  $TMP/s.tar.gz" | sha256sum -c --quiet || { echo "받은 파일이 달라서 멈췄어요"; exit 1; }
tar -xzf "$TMP/s.tar.gz" -C "$APP"
cp "$APP/code.sh" "$APP/login.sh" "$HOME/aichat/"  # 옮기면 잠금장치가 파일이 없어졌다고 봄
printf '{"host": "%s", "ip": "%s"}\n' "$HOST" "$IP" > "$DATA/host.json"

if [ -z "${AICHAT_TEST:-}" ]; then
  sudo tee /etc/caddy/Caddyfile >/dev/null <<EOF
$HOST {
  reverse_proxy 127.0.0.1:8787
}
EOF
  sudo tee /etc/systemd/system/aichat.service >/dev/null <<EOF
[Unit]
Description=AI chat room
After=network-online.target

[Service]
User=$USER
WorkingDirectory=$HOME/aichat
# 바꾸는 도중에 서버가 꺼졌으면 이전 버전으로 켬
ExecStartPre=/bin/sh -c '[ -d $APP ] || mv $APP.old $APP'
Environment=PATH=$HOME/.local/bin:/usr/local/bin:/usr/bin:/bin
ExecStart=/usr/bin/python3 $APP/server.py
Restart=always
RestartSec=3

[Install]
WantedBy=multi-user.target
EOF
  # 새벽 4~5시(한국 시간)에 새 버전이 있으면 저절로 바꿈. 🔑 AI 연결 화면에서 끌 수 있음
  sudo tee /etc/systemd/system/aichat-update.service >/dev/null <<EOF
[Unit]
Description=AI chat room update
After=network-online.target

[Service]
Type=oneshot
User=$USER
WorkingDirectory=$APP
ExecStart=/usr/bin/python3 $APP/update.py
TimeoutStartSec=2h
EOF
  sudo tee /etc/systemd/system/aichat-update.timer >/dev/null <<EOF
[Unit]
Description=AI chat room update at dawn

[Timer]
OnCalendar=*-*-* 04:00:00 Asia/Seoul
RandomizedDelaySec=1h
Persistent=true

[Install]
WantedBy=timers.target
EOF
  sudo systemctl daemon-reload
  sudo systemctl enable -q aichat caddy
  sudo systemctl enable -q --now aichat-update.timer
  sudo systemctl restart aichat caddy
  step "확인"
  for i in $(seq 1 40); do
    curl -fsS --max-time 5 "https://$HOST/api/hello" 2>/dev/null | grep -q aichat && { echo "단톡방 서버가 켜졌어요"; exit 0; }
    sleep 3
  done
  echo "서버가 아직 안 열려요. 몇 분 뒤에 같은 설치 글자를 다시 붙여 넣어 주세요."; exit 1
fi
