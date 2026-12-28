#!/bin/bash
# 나만의 AI 단톡방 — 구글 클라우드 창(Cloud Shell)에 붙여 넣는 설치 시작 프로그램.
# 여러 번 실행해도 괜찮아요. 이미 된 부분은 건너뜀.
set -u
BASE="${AICHAT_BASE:-https://tearljh-max.github.io/my-ai-chat}"
NAME=aichat; REGION=us-west1; ZONE=us-west1-b
say()  { printf '\n\033[1;35m▶ %s\033[0m\n' "$1"; }
# stop 막힌곳이름 "까닭": 안내 화면의 그 자리로 바로 가는 주소를 같이 보여 줌
stop() {
  printf '\n\033[1;31m멈췄어요: %s\033[0m\n' "$2"
  [ "$1" = no ] || printf '\n\033[1;33m푸는 방법 보기 (눌러 주세요): %s/#stuck=%s\033[0m\n' "$BASE" "$1"
  echo "고친 다음 같은 글자를 한 번 더 붙여 넣으면 이어서 해요."; exit 1
}
ask()  { local a; read -r -p "$1" a </dev/tty || a=""; printf '%s' "$a"; }

command -v gcloud >/dev/null || stop paste "구글 클라우드 창에서 실행해 주세요."
G() { gcloud --project="$PROJECT" --quiet "$@"; }
S() { G compute ssh $NAME --zone=$ZONE "$@"; }
find_room() { PROJECT=$(gcloud projects list --filter='labels.app=aichat AND lifecycleState=ACTIVE' --format='value(projectId)' --limit=1 2>/dev/null); }

# 사람 같은 목소리: 이 서버 주소에서 음성 만들기에만 쓸 수 있는 열쇠를 만들어 서버에 넣음.
# 한 달 무료가 100만 글자라서 서버가 90만 글자에서 멈춤. 안 돼도 단톡방은 휴대폰 목소리로 읽으므로 설치를 멈추지 않음
voice_on() {
  local ip k v i
  ip=$(G compute addresses describe $NAME --region=$REGION --format='value(address)' 2>/dev/null)
  [ -n "$ip" ] || return 1
  G services enable texttospeech.googleapis.com apikeys.googleapis.com >/dev/null 2>&1 || return 1
  k=$(G services api-keys list --filter='displayName=aichat-voice' --format='value(name)' --limit=1 2>/dev/null)
  if [ -z "$k" ]; then
    G services api-keys create --display-name=aichat-voice --api-target=service=texttospeech.googleapis.com --allowed-ips="$ip" >/dev/null 2>&1 || return 1
    k=$(G services api-keys list --filter='displayName=aichat-voice' --format='value(name)' --limit=1 2>/dev/null)
  fi
  [ -n "$k" ] || return 1
  v=$(G services api-keys get-key-string "$k" --format='value(keyString)' 2>/dev/null)
  [ -n "$v" ] || return 1
  printf '%s' "$v" | S --command='umask 077; cat > ~/aichat/data/say_key.new && mv ~/aichat/data/say_key.new ~/aichat/data/say_key.txt' >/dev/null 2>&1 || return 1
  for i in 1 2 3 4 5 6; do  # 새 열쇠는 몇 분 뒤부터 될 때가 있음
    S --command='cd ~/aichat/app && python3 say.py' </dev/null >/dev/null 2>&1 && return 0
    sleep "${AICHAT_SLEEP:-15}"
  done
  return 2
}
voice_say() {
  voice_on
  case $? in
    0) echo "사람 같은 목소리를 켰어요. 앱을 껐다 켜면 돼요.";;
    2) echo "목소리를 준비했어요. 구글에서 켜지는 데 몇 분 더 걸릴 수 있어요. 10분 뒤에 앱을 껐다 켜고 들어 보세요.";;
    *) echo "사람 같은 목소리는 켜지 못했어요. 단톡방은 휴대폰 목소리로 읽어요."; return 1;;
  esac
}

# 안내 화면이 붙여 넣는 글자에 넣어 준 짝 이름(아무도 못 맞히는 20글자). 있으면 연결 코드를 이 사람의 구글 저장 공간에 잠깐 두고,
# 안내 화면이 그 이름으로 찾아가 저절로 이어 줌. 코드는 1시간에 한 번만 쓸 수 있고 파일은 하루 뒤 지워짐. 안 돼도 코드는 화면에 그대로 나옴
PAIR=""; [[ "${1:-}" =~ ^[a-z0-9]{20}$ ]] && PAIR="aichat-pair-$1"
pair_put() {
  local d b
  d=$(mktemp -d) || return 1
  printf '%s|%s' "$1" "$(( $(date +%s) + 3300 ))" > "$d/c"
  echo '[{"origin":["*"],"method":["GET"],"responseHeader":["Content-Type"],"maxAgeSeconds":60}]' > "$d/cors"
  echo '{"rule":[{"action":{"type":"Delete"},"condition":{"age":1}}]}' > "$d/life"
  G services enable storage.googleapis.com >/dev/null 2>&1
  for b in $(G storage buckets list --format='value(name)' 2>/dev/null | grep '^aichat-pair-'); do  # 지난번 것은 치움
    [ "$b" = "$PAIR" ] || G storage rm --recursive "gs://$b" >/dev/null 2>&1
  done
  G storage buckets create "gs://$PAIR" --location=$REGION --uniform-bucket-level-access --no-public-access-prevention >/dev/null 2>&1
  G storage buckets update "gs://$PAIR" --cors-file="$d/cors" --lifecycle-file="$d/life" >/dev/null 2>&1 &&
    G storage cp "$d/c" "gs://$PAIR/c" --cache-control=no-store --content-type=text/plain >/dev/null 2>&1 &&
    G storage buckets add-iam-policy-binding "gs://$PAIR" --member=allUsers --role=roles/storage.legacyObjectReader >/dev/null 2>&1
  b=$?; rm -r "$d"; return $b
}

if [ "${1:-}" = login ] || [ "${1:-}" = voice ]; then  # 설치는 건너뛰고 AI 로그인이나 목소리만 함
  say "내 서버를 찾아요 (1분쯤)"
  gcloud auth list --filter=status:ACTIVE --format='value(account)' 2>/dev/null | grep -q . || stop allow "구글 로그인이 안 됐어요. 창을 닫고 다시 열어 주세요."
  find_room
  STATE=""; [ -n "$PROJECT" ] && STATE=$(G compute instances describe $NAME --zone=$ZONE --format='value(status)' 2>/dev/null)
  [ -n "$STATE" ] || stop nosrv "이 구글 계정에는 단톡방 서버가 없어요."
  [ "$STATE" = RUNNING ] || G compute instances start $NAME --zone=$ZONE >/dev/null || stop server "서버를 켜지 못했어요."
  for i in $(seq 1 12); do S --command=true >/dev/null 2>&1 && break; [ "$i" = 12 ] && stop ssh "서버에 들어가지 못했어요. 2~3분 뒤에 다시 해 주세요."; sleep 10; done
  if [ "$1" = voice ]; then
    S --command="test -f ~/aichat/app/say.py" 2>/dev/null || stop old "먼저 새 버전으로 바꿔야 해요."
    say "사람 같은 목소리 켜기 (2~3분)"
    voice_say || stop voice "목소리를 켜지 못했어요."
    exit 0
  fi
  S --command="test -f ~/aichat/login.sh" 2>/dev/null || stop old "먼저 새 버전으로 바꿔야 해요."
  S --ssh-flag=-t --command="bash ~/aichat/login.sh" </dev/tty || stop red "로그인을 끝내지 못했어요."
  echo; echo "끝났어요! 단톡방으로 돌아가서 물어보세요."; exit 0
fi

clear 2>/dev/null
cat <<'TXT'
==============================================
  나만의 AI 단톡방 만들기
==============================================
 10~15분쯤 걸려요. 이 창을 닫지 말고 화면을 켜 두세요.

 [돈 이야기 — 꼭 읽어 주세요]
 - 구글에 처음 가입하면 90일 동안 쓰는 무료 체험 금액을 줘요.
 - 체험이 끝나면 서버는 무료 범위여도 인터넷 주소 값이
   한 달에 약 3.65달러(5천 원 안팎) 나와요.
 - 체험 뒤에도 쓰려면 구글에서 '유료 계정으로 업그레이드'를
   눌러야 하고, 안 누르면 서버가 멈춰요.
 - 많이 쓰면 더 나올 수 있어요.
 - AI 목소리는 구글이 한 달에 무료로 주는 만큼만 쓰고 멈춰요.
 - 지피티와 제미나이는 나중에 앱에서 내 계정으로 로그인해요.
   AI 요금을 따로 내지 않아도 돼요.
TXT
case "$(ask $'\n읽었고 계속하려면 y 를 누르고 엔터: ' | tr -d '[:space:]')" in  # 휴대폰 자판은 첫 글자가 대문자가 되거나 한글로 쳐질 때가 많음
  y|Y|yes|Yes|YES|ㅛ|네|예) ;;
  *) stop no "계속하지 않기로 했어요. 만들어진 것은 없어요. 하려면 y 를 눌러 주세요.";;
esac

say "1/6 구글 계정 확인"
gcloud auth list --filter=status:ACTIVE --format='value(account)' 2>/dev/null | grep -q . || stop allow "구글 로그인이 안 됐어요. 창을 닫고 다시 열어 주세요."
find_room
if [ -z "$PROJECT" ]; then
  PROJECT="aichat-$(date +%s | tail -c 7)$((RANDOM % 900 + 100))"
  gcloud projects create "$PROJECT" --name="AI chat room" --labels=app=aichat --quiet || stop proj "프로젝트를 만들지 못했어요. 구글 화면에서 약관에 동의했는지 확인해 주세요."
fi

say "2/6 결제 계정 확인"
BILL=""; AGAIN=""
while [ "$(gcloud billing projects describe "$PROJECT" --format='value(billingEnabled)' 2>/dev/null)" != True ]; do
  BILL=$(gcloud billing accounts list --filter=open=true --format='value(name.basename())' 2>/dev/null)
  if [ "$(printf '%s' "$BILL" | grep -c .)" = 1 ]; then
    gcloud billing projects link "$PROJECT" --billing-account="$BILL" --quiet >/dev/null 2>&1 && { sleep 5; continue; }
  fi
  [ -z "$AGAIN" ] || echo "아직 등록이 안 보여요. 방금 끝냈으면 1분쯤 뒤에 엔터를 눌러 주세요."
  AGAIN=1
  if [ -z "$BILL" ]; then
    echo "카드 등록이 필요해요. 아래 주소를 눌러서 등록해 주세요."
    echo "  https://console.cloud.google.com/freetrial"
    echo "전에 구글 클라우드를 써 본 적이 있으면 이 주소에서 해 주세요."
    echo "  https://console.cloud.google.com/billing"
  else
    echo "등록된 카드(결제 계정)를 골라야 해요. 아래 주소를 눌러서 골라 주세요."
    echo "  https://console.cloud.google.com/billing/linkedaccount?project=$PROJECT"
  fi
  case "$(ask '등록했으면 엔터, 그만하려면 q 를 누르고 엔터: ' | tr -d '[:space:]')" in q|Q|ㅂ) stop card "카드 등록 전이에요.";; esac
done
BILL=$(gcloud billing projects describe "$PROJECT" --format='value(billingAccountName.basename())' 2>/dev/null)

say "3/6 서버 기능 켜기 (1~2분)"
G services enable compute.googleapis.com billingbudgets.googleapis.com || stop svc "구글 서버 기능을 켜지 못했어요. 몇 분 뒤에 다시 해 주세요."
# 요금 알림: 실패해도 설치는 계속하되 알려 줌
CUR=$(gcloud billing accounts describe "$BILL" --format='value(currencyCode)' 2>/dev/null)
case "$CUR" in KRW) LIMIT=8000;; USD) LIMIT=6;; *) LIMIT="";; esac
if ! gcloud billing budgets list --billing-account="$BILL" --format='value(displayName)' 2>/dev/null | grep -qx "$PROJECT"; then
  if [ -n "$LIMIT" ] && gcloud billing budgets create --billing-account="$BILL" --display-name="$PROJECT" --budget-amount="$LIMIT$CUR" \
      --filter-projects="projects/$PROJECT" --threshold-rule=percent=0.5 --threshold-rule=percent=1.0 --quiet >/dev/null 2>&1; then
    echo "요금 알림을 켰어요: 한 달 $LIMIT $CUR 의 절반을 넘으면 메일이 와요. (알림만 오고 자동으로 멈추지는 않아요)"
  else
    echo "요금 알림은 켜지 못했어요. 구글 '결제 > 예산 및 알림'에서 직접 켜 주세요."
  fi
fi

say "4/6 서버 만들기 (1~2분)"
G compute firewall-rules describe aichat-web >/dev/null 2>&1 ||
  G compute firewall-rules create aichat-web --allow=tcp:80,tcp:443 --target-tags=aichat --source-ranges=0.0.0.0/0 >/dev/null || stop svc "인터넷 통로를 열지 못했어요."
G compute addresses describe $NAME --region=$REGION >/dev/null 2>&1 ||
  G compute addresses create $NAME --region=$REGION >/dev/null || stop svc "인터넷 주소를 받지 못했어요."
IP=$(G compute addresses describe $NAME --region=$REGION --format='value(address)')
[ -n "$IP" ] || stop svc "인터넷 주소를 읽지 못했어요."
if ! G compute instances describe $NAME --zone=$ZONE >/dev/null 2>&1; then
  G compute instances create $NAME --zone=$ZONE --machine-type=e2-micro --image-family=debian-12 --image-project=debian-cloud \
    --boot-disk-size=30GB --boot-disk-type=pd-standard --address="$IP" --tags=aichat --no-service-account --no-scopes >/dev/null ||
    { G compute addresses delete $NAME --region=$REGION >/dev/null 2>&1; stop server "서버를 만들지 못했어요. 주소는 도로 돌려줬어요."; }
fi
[ "$(G compute instances describe $NAME --zone=$ZONE --format='value(status)')" = RUNNING ] || G compute instances start $NAME --zone=$ZONE >/dev/null || stop server "서버를 켜지 못했어요."

say "5/6 프로그램 설치 (5~10분, 글자가 많이 지나가도 괜찮아요)"
for i in $(seq 1 12); do S --command=true >/dev/null 2>&1 && break; [ "$i" = 12 ] && stop ssh "서버에 들어가지 못했어요. 2~3분 뒤에 다시 해 주세요."; sleep 10; done
S --command="set -o pipefail; curl -fsSL '$BASE/install.sh' | AICHAT_BASE='$BASE' bash -s -- '$IP'" || stop red "설치가 끝나지 않았어요."

echo "새 버전이 나오면 새벽에 저절로 바뀌어요. 원하지 않으면 단톡방의 AI 연결 화면에서 끌 수 있어요."

echo "AI 목소리를 준비해요 (1~2분)"
voice_say || true

say "6/6 단톡방 여는 링크 받기"
echo "지피티와 제미나이 로그인은 단톡방을 연 다음 앱에서 해요."
OUT=$(S --command="bash ~/aichat/code.sh") || stop red "연결 코드를 받지 못했어요."
CODE=$(printf '%s' "$OUT" | grep -oE '[2-9a-z]{4}-[2-9a-z]{4}-[2-9a-z]{4}' | tail -1)
AUTO=""; [ -n "$PAIR" ] && [ -n "$CODE" ] && pair_put "$CODE" && AUTO=1
printf '%s\n' "$OUT"
[ -z "$AUTO" ] || printf '\n\033[1;33m코드를 옮기지 않아도 돼요.\n설치 안내 화면으로 돌아가면 1~2분 안에 저절로 이어져요.\033[0m\n'
