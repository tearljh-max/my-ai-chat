#!/bin/bash
# 내 AI 단톡방 서버를 모두 지움 (구글 클라우드 창에서 실행). 대화와 사진도 같이 사라짐.
PROJECT=$(gcloud projects list --filter='labels.app=aichat AND lifecycleState=ACTIVE' --format='value(projectId)' --limit=1 2>/dev/null)
[ -n "$PROJECT" ] || { echo "지울 단톡방 서버가 없어요."; exit 0; }
echo "내 AI 단톡방 서버($PROJECT)를 지워요. 대화, 사진, 비밀번호가 모두 사라져요."
read -r -p "정말 지우려면 '지우기' 라고 쓰고 엔터: " a </dev/tty
[ "$a" = "지우기" ] || { echo "지우지 않았어요."; exit 0; }
if gcloud projects delete "$PROJECT" --quiet; then
  B=$(gcloud billing accounts list --format='value(name.basename())' 2>/dev/null)
  for b in $B; do  # 이 서버에만 걸어 둔 요금 알림도 정리 (실패해도 요금과는 상관없음)
    for n in $(gcloud billing budgets list --billing-account="$b" --filter="displayName=$PROJECT" --format='value(name)' 2>/dev/null); do
      gcloud billing budgets delete "$n" --quiet >/dev/null 2>&1
    done
  done
  echo "지웠어요. 30일 안에는 구글 클라우드 '리소스 관리'에서 되살릴 수 있고, 그 뒤에는 완전히 없어져요."
else
  echo "지우지 못했어요. 요금이 계속 나올 수 있으니 구글 클라우드 화면에서 직접 확인해 주세요."; exit 1
fi
