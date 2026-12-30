# 집 맥 AI를 밖에서 말로 시키기 — 원격 브리지 1장 가이드

> 밖에서 폰으로 "집 맥에 있는 클로드한테 이거 시켜 줘" 한마디면, 집에 켜 둔 맥이 대신 일하고 결과를 돌려줍니다.
> 준비물은 **계속 켜 둘 맥 한 대**와 **무료 Cloudflare 계정 하나**. 아래 두 단계면 끝납니다.

---

## ① 어사이드(또는 클로드)에게 복붙할 문장

집 맥에서 평소 쓰는 AI 비서(어사이드·클로드 등)의 채팅창을 열고, 아래 글을 **통째로 복사해서** 붙여넣으세요.

```text
집에 켜 둔 맥에서 '원격 브리지'를 설치해 줘.
목표는 밖에서 말로 지시하면 이 맥이 대신 일하고 결과를 돌려주게 하는 거야.

지켜야 할 것
1. 지금 돌고 있는 AI(클로드·어사이드 등)의 설정·로그인 파일과 실행 중인 앱은 절대 건드리지 말고 확인만 해.
2. 아래 명령어로 설치 스크립트를 받아서 실행해 줘. (이미 ~/Downloads/setup.sh 가 있으면 그 파일을 먼저 확인하고 실행해도 돼)
   curl -fsSL https://raw.githubusercontent.com/ggumsikpan/remote-bridge/main/setup.sh -o ~/Downloads/setup.sh && bash ~/Downloads/setup.sh
3. 실행 중 "Claude Code 설치할까요?", "Codex CLI 설치할까요?" 같은 질문이 나오면 전부 N(또는 Enter)으로 넘겨. 이미 설치된 AI만 쓸게.
4. 화면에 Claim URL(https://dash.cloudflare.com/claim-preview?... )이 나오면 60분 안에 열어야 해. 브라우저로 열어 주고, Cloudflare 무료 계정 로그인과 연결은 내가 직접 할 때까지 기다려 줘.
5. 설치가 끝나면 터미널 마지막에 `주소:` 와 `토큰:` 두 줄이 나와. 그 두 줄을 한 글자도 바꾸지 말고 그대로 알려 줘.
6. bridge.py가 켜진 채로 계속 돌고 있는지 확인해 줘. 터미널 창을 닫지 말고, `[대기] 작업 폴링 중...` 이 보이면 성공이야. 맥이 잠들지 않게 하는 방법(시스템 설정 > 잠금 화면 > '디스플레이가 꺼져 있어도 잠자기 방지' 또는 `caffeinate -dimsu`)도 같이 알려 줘.
7. 앞으로 이 중계 서버(workers.dev 주소)에 요청할 때는 꼭 `User-Agent: RemoteBridge/2.0` 헤더를 붙여 줘. curl 기본 헤더는 Cloudflare 봇 확인에 걸려 403 'Just a moment...' 가 뜨거든.

실행 중에 막히면 오류 메시지를 그대로 보여 주고, 내가 뭘 해야 하는지 한 줄로 알려 줘.
```

설치가 진행되는 동안 이것만 확인하면 됩니다.

- **미설치 AI 질문은 `N`** — "Claude Code 설치할까요?", "Codex CLI 설치할까요?"가 나오면 전부 `N`(또는 Enter).
- **Cloudflare Claim URL은 본인이 직접** — 화면에 `https://dash.cloudflare.com/claim-preview?...` 주소가 나오면 **60분 안에** 브라우저에서 열어 무료 Cloudflare 계정으로 로그인하고 연결하세요.
- **끝나면 `주소:`·`토큰:` 2줄 회신** — 터미널 마지막에 나오는 두 줄을 어사이드가 그대로 알려 줍니다. (스크립트가 클립보드에도 자동으로 복사해 줍니다)
- **`bridge.py` 유지** — 터미널 창을 닫지 말고 그대로 두세요. `[대기] 작업 폴링 중...`이 보이면 설치 성공입니다.

> 터미널에서 직접 하실 분은, 위 문장 대신 이 한 줄을 붙여넣어도 됩니다.
> ```bash
> curl -fsSL https://raw.githubusercontent.com/ggumsikpan/remote-bridge/main/setup.sh -o ~/Downloads/setup.sh && bash ~/Downloads/setup.sh
> ```

---

## ② 피클에게 복붙할 문장

어사이드가 알려 준 `주소:`·`토큰:` 두 줄을 그대로 넣어, 피클 채팅창에 아래를 붙여넣으세요.

```text
주소: https://(어사이드가 알려 준 workers.dev 주소)
토큰: (어사이드가 알려 준 토큰)

앞으로 집 PC 클로드/어사이드에 일 시켜 달라고 하면 여기로 보내 줘. 요청할 땐 `User-Agent: RemoteBridge/2.0` 헤더 꼭 넣어.
```

끝입니다. 이제 밖에서 "집 맥에서 클로드로 이거 해 줘"라고 말하면 됩니다. 🎉

---

## 자주 막히는 3가지

### 1) Cloudflare 연결을 못 끝냈어요

- **증상**: Claim URL을 그냥 닫았거나 60분이 지남 → `workers.dev` 주소가 안 열리거나 `401 unauthorized`.
- **해결**: 터미널 로그에서 `Claim URL: https://dash.cloudflare.com/claim-preview?...` 줄을 찾아 다시 열고, **60분 안에** 무료 Cloudflare 계정으로 로그인해 연결하세요. 로그를 지웠다면 `setup.sh`를 한 번 더 실행하면 됩니다. (기존 토큰은 그대로 유지)
- 터미널에 `[주의] 자동 secret 등록이 실패했습니다`가 보였다면 아래 한 줄을 실행하세요.
  ```bash
  cd ~/.remote-bridge/worker && npx wrangler login && npx wrangler secret put RELAY_TOKEN < ~/.remote-bridge/.relay_token
  ```

### 2) `curl`을 쐈더니 403 `Just a moment...`

- 중계 서버 문제가 아니라, **Cloudflare 봇 확인이 curl 기본 헤더를 막은 것**입니다.
- 요청에 **`User-Agent: RemoteBridge/2.0`** 헤더를 붙이면 200 OK로 통과합니다. (설치 스크립트와 `bridge.py`는 이미 붙이고 있습니다)

  ```bash
  curl -sS -H 'User-Agent: RemoteBridge/2.0' 'https://<내 릴레이 주소>/health'
  ```

- 피클에게 부탁할 때도 "중계 서버에 요청할 땐 `User-Agent: RemoteBridge/2.0` 헤더 꼭 넣어"라고 말해 두세요. (②의 문장에 이미 들어 있습니다)

### 3) 맥이 잠들었거나 `bridge.py`가 꺼졌어요

- **증상**: 지시를 넣었는데 상태가 `queued`에서 넘어가지 않습니다.
- **잠자기 방지**: 시스템 설정 → 잠금 화면 → "디스플레이가 꺼져 있어도 잠자기 방지"를 켜거나, 별도 터미널에서 `caffeinate -dimsu`를 실행해 둡니다.
- **다시 켜기**:
  ```bash
  RELAY_URL="$(cat ~/.remote-bridge/.relay_url)" RELAY_TOKEN="$(cat ~/.remote-bridge/.relay_token)" python3 ~/.remote-bridge/bridge.py
  ```
- **중지**: 브리지가 도는 터미널에서 `Ctrl+C`
- **삭제**: `Ctrl+C`로 멈춘 뒤 아래를 실행하고, Cloudflare 대시보드 → Workers & Pages → `remote-bridge-relay` → Delete.
  ```bash
  rm -rf ~/.remote-bridge
  ```

---

## 보안 주의 — 토큰은 절대 공개하지 마세요

- **토큰은 비밀번호와 같습니다.** `주소:`·`토큰:` 두 줄은 본인과 본인 AI 비서만 아는 곳에만 두세요.
- **공개 공간에 절대 올리지 마세요**: 스레드·블로그·카톡 단톡방·오픈채팅·깃허브·유튜브 설명란·스크린샷.
- `.relay_token`·`.relay_url`·`sessions.json` 파일은 절대 깃허브에 커밋하지 마세요.
- **토큰이 샜다면 바로 교체**:
  ```bash
  cd ~/.remote-bridge/worker
  openssl rand -hex 24 > ~/.remote-bridge/.relay_token
  npx wrangler secret put RELAY_TOKEN < ~/.remote-bridge/.relay_token
  ```
  그다음 브리지를 껐다가 다시 켜면 새 토큰으로 동작합니다. (기존 토큰은 무효)
