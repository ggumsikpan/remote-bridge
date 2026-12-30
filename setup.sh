#!/usr/bin/env bash
set -euo pipefail

# ============================================================
# 원격 브리지 (Remote Bridge) - macOS 설치 스크립트
# ------------------------------------------------------------
# · 밖에서 말로 지시 → Cloudflare Workers 중계(무료) → 집 맥의 bridge.py → CLI AI 실행
# · 모든 파일은 ~/.remote-bridge 폴더 안에만 만듭니다. 기존 AI 도구 설정·로그인은 건드리지 않습니다.
# · 실행: bash setup.sh   (중지: Ctrl+C / 삭제: rm -rf ~/.remote-bridge)
# ============================================================

BASE_DIR="$HOME/.remote-bridge"
WORKER_DIR="$BASE_DIR/worker"
BRIDGE_FILE="$BASE_DIR/bridge.py"
TOKEN_FILE="$BASE_DIR/.relay_token"
URL_FILE="$BASE_DIR/.relay_url"
WORKER_NAME="remote-bridge-relay"
PC_NAME="${RB_PC_NAME:-집 맥}"
BRIDGE_UA="RemoteBridge/2.0"

echo "========================================="
echo " 원격 브리지 macOS 설치기"
echo " 작업 폴더: $BASE_DIR"
echo "========================================="

# 1. 필수 런타임 확인
missing=()
for cmd in node npm python3 openssl; do
  if ! command -v "$cmd" >/dev/null 2>&1; then
    missing+=("$cmd")
  fi
done
if [ "${#missing[@]}" -gt 0 ]; then
  echo "[중단] 먼저 설치가 필요한 도구: ${missing[*]}"
  echo "  Homebrew가 있다면: brew install node python"
  echo "  설치 후 이 스크립트를 다시 실행해 주세요."
  exit 1
fi

# 2. 이미 설치된 AI 도구 확인 (기존 설정/로그인은 절대 건드리지 않음)
echo ""
echo "[1/5] 설치된 AI 도구 확인 중..."
for ag in claude codex agy aside; do
  if command -v "$ag" >/dev/null 2>&1; then
    echo "  - $ag: 설치됨 ($(command -v "$ag")) [건너뜀]"
  else
    echo "  - $ag: 미설치"
  fi
done

# 3. 미설치 AI 선택 설치 (원하는 것만, 기본 Enter=건너뛰기)
if ! command -v claude >/dev/null 2>&1; then
  read -r -p "Claude Code(claude)를 설치할까요? (유료/로그인 필요, y/N): " ans || true
  if [[ "${ans:-N}" =~ ^[Yy]$ ]]; then
    npm install -g @anthropic-ai/claude-code || echo "  [안내] claude 설치 실패 — 나중에 수동 설치 가능합니다."
  fi
fi
if ! command -v codex >/dev/null 2>&1; then
  read -r -p "Codex CLI(codex)를 설치할까요? (유료/로그인 필요, y/N): " ans || true
  if [[ "${ans:-N}" =~ ^[Yy]$ ]]; then
    npm install -g @openai/codex || echo "  [안내] codex 설치 실패 — 나중에 수동 설치 가능합니다."
  fi
fi

# 4. 전용 폴더 생성 및 파일 작성
echo ""
echo "[2/5] 전용 폴더($BASE_DIR)에 Worker·브리지 파일 생성 중..."
mkdir -p "$WORKER_DIR/src" "$BASE_DIR/runs"

# 랜덤 Bearer 토큰 (재실행 시 기존 유지)
if [ ! -f "$TOKEN_FILE" ]; then
  umask 077
  openssl rand -hex 24 > "$TOKEN_FILE"
fi
RELAY_TOKEN="$(tr -d '\r\n' < "$TOKEN_FILE")"

cat > "$WORKER_DIR/wrangler.toml" <<'EOF'
name = "remote-bridge-relay"
main = "src/index.js"
compatibility_date = "2026-06-11"

[[durable_objects.bindings]]
name = "RELAY"
class_name = "RemoteBridgeRelay"

[[migrations]]
tag = "v1"
new_sqlite_classes = ["RemoteBridgeRelay"]
EOF

cat > "$WORKER_DIR/src/index.js" <<'EOF'
export class RemoteBridgeRelay {
  constructor(ctx, env) {
    this.ctx = ctx;
    this.env = env;
    this.sql = ctx.storage.sql;
    this.sql.exec(`
      CREATE TABLE IF NOT EXISTS tasks (
        id TEXT PRIMARY KEY,
        job_code TEXT,
        title TEXT,
        agent TEXT,
        prompt TEXT,
        status TEXT,
        note TEXT,
        log TEXT,
        session_id TEXT,
        claimed INTEGER DEFAULT 0,
        created_at TEXT,
        updated_at TEXT
      );
      CREATE TABLE IF NOT EXISTS meta (
        k TEXT PRIMARY KEY,
        v TEXT
      );
    `);
  }

  json(data, status = 200) {
    return new Response(JSON.stringify(data), {
      status,
      headers: {
        "content-type": "application/json; charset=utf-8",
        "access-control-allow-origin": "*",
        "access-control-allow-headers": "authorization, content-type",
        "access-control-allow-methods": "GET, POST, OPTIONS",
      },
    });
  }

  async fetch(req) {
    if (req.method === "OPTIONS") return this.json({ ok: true });
    const url = new URL(req.url);
    const path = url.pathname;
    const now = new Date().toISOString();

    if (path === "/health") {
      const cnt = this.sql.exec("SELECT COUNT(*) AS c FROM tasks").one().c;
      return this.json({ ok: true, sqlite: true, tasks: cnt, time: now });
    }

    if (path === "/register" && req.method === "POST") {
      const body = await req.json();
      this.sql.exec(
        "INSERT OR REPLACE INTO meta (k, v) VALUES ('agents', ?), ('pc_name', ?), ('last_seen', ?)",
        JSON.stringify(body.agents || {}),
        String(body.pc_name || ""),
        now
      );
      return this.json({ ok: true, time: now });
    }

    if (path === "/agents") {
      const rows = [...this.sql.exec("SELECT k, v FROM meta")];
      const map = Object.fromEntries(rows.map((r) => [r.k, r.v]));
      return this.json({
        ok: true,
        agents: map.agents ? JSON.parse(map.agents) : {},
        pc_name: map.pc_name || "",
        last_seen: map.last_seen || "",
      });
    }

    if (path === "/enqueue" && req.method === "POST") {
      const body = await req.json();
      const id = String(body.id || crypto.randomUUID());
      this.sql.exec(
        `INSERT OR REPLACE INTO tasks
         (id, job_code, title, agent, prompt, status, note, log, session_id, claimed, created_at, updated_at)
         VALUES (?, ?, ?, ?, ?, 'queued', ?, '', ?, 0, ?, ?)`,
        id,
        String(body.job_code || ""),
        String(body.title || ""),
        String(body.agent || "claude"),
        String(body.prompt || ""),
        String(body.note || "대기 중"),
        String(body.session_id || ""),
        now,
        now
      );
      return this.json({ ok: true, id, status: "queued" });
    }

    if (path === "/poll" && req.method === "POST") {
      const row = [...this.sql.exec(
        "SELECT * FROM tasks WHERE status = 'queued' AND claimed = 0 ORDER BY created_at ASC LIMIT 1"
      )][0];
      if (!row) return this.json({ ok: true, task: null });
      this.sql.exec(
        "UPDATE tasks SET claimed = 1, status = 'working', note = '실행 시작', updated_at = ? WHERE id = ? AND claimed = 0",
        now,
        row.id
      );
      const updated = this.sql.exec("SELECT * FROM tasks WHERE id = ?", row.id).one();
      if (updated.claimed !== 1) return this.json({ ok: true, task: null });
      return this.json({ ok: true, task: updated });
    }

    if (path === "/progress" && req.method === "POST") {
      const body = await req.json();
      this.sql.exec(
        "UPDATE tasks SET note = ?, log = ?, updated_at = ? WHERE id = ?",
        String(body.note || ""),
        String(body.log || ""),
        now,
        String(body.id || "")
      );
      return this.json({ ok: true });
    }

    if (path === "/result" && req.method === "POST") {
      const body = await req.json();
      this.sql.exec(
        "UPDATE tasks SET status = ?, note = ?, log = ?, session_id = ?, updated_at = ? WHERE id = ?",
        String(body.status || "done"),
        String(body.note || ""),
        String(body.log || ""),
        String(body.session_id || ""),
        now,
        String(body.id || "")
      );
      return this.json({ ok: true });
    }

    if (path === "/status") {
      const id = url.searchParams.get("id");
      if (id) {
        const rows = [...this.sql.exec("SELECT * FROM tasks WHERE id = ?", id)];
        return this.json({ ok: true, task: rows[0] || null });
      }
      const rows = [...this.sql.exec("SELECT * FROM tasks ORDER BY updated_at DESC LIMIT 20")];
      return this.json({ ok: true, tasks: rows });
    }

    return this.json({ ok: false, error: "not_found" }, 404);
  }
}

export default {
  async fetch(req, env) {
    const url = new URL(req.url);
    if (url.pathname !== "/health") {
      const expected = env.RELAY_TOKEN || "";
      const got = (req.headers.get("authorization") || "").replace(/^Bearer\s+/i, "");
      if (!expected || got !== expected) {
        return new Response(JSON.stringify({ ok: false, error: "unauthorized" }), {
          status: 401,
          headers: { "content-type": "application/json; charset=utf-8" },
        });
      }
    }
    const stub = env.RELAY.get(env.RELAY.idFromName("global"));
    return stub.fetch(req);
  },
};
EOF

cat > "$BRIDGE_FILE" <<'EOF'
#!/usr/bin/env python3
import concurrent.futures
import json
import os
import shutil
import subprocess
import threading
import time
import urllib.error
import urllib.request
from pathlib import Path

BASE = Path.home() / ".remote-bridge"
RELAY_URL = os.environ["RELAY_URL"].rstrip("/")
RELAY_TOKEN = os.environ["RELAY_TOKEN"]
PC_NAME = os.environ.get("RB_PC_NAME", "집 맥")
SESSIONS_FILE = BASE / "sessions.json"
RUNS_DIR = BASE / "runs"
RUNS_DIR.mkdir(parents=True, exist_ok=True)

HEADERS = {
    "Authorization": f"Bearer {RELAY_TOKEN}",
    "Content-Type": "application/json",
    "User-Agent": "RemoteBridge/2.0",
}

locks = {k: threading.Lock() for k in ("claude", "codex", "agy", "aside")}
sessions_lock = threading.Lock()


def api_post(path, payload):
    data = json.dumps(payload).encode("utf-8")
    req = urllib.request.Request(f"{RELAY_URL}{path}", data=data, headers=HEADERS, method="POST")
    with urllib.request.urlopen(req, timeout=20) as resp:
        return json.loads(resp.read().decode("utf-8"))


def detect_agents():
    found = {}
    for name in ("claude", "codex", "agy", "aside"):
        p = shutil.which(name)
        found[name] = {"status": "connected" if p else "missing", "path": p or ""}
    return found


def load_sessions():
    if SESSIONS_FILE.exists():
        try:
            return json.loads(SESSIONS_FILE.read_text(encoding="utf-8"))
        except Exception:
            return {}
    return {}


def save_session(agent, sid):
    if not sid:
        return
    with sessions_lock:
        s = load_sessions()
        s[agent] = sid
        SESSIONS_FILE.write_text(json.dumps(s, ensure_ascii=False, indent=2), encoding="utf-8")


def build_cmd(agent, prompt, sid):
    if agent == "claude":
        cmd = ["claude", "-p", prompt, "--output-format", "json"]
        if sid:
            cmd += ["--resume", sid]
        return cmd
    if agent == "codex":
        if sid:
            return ["codex", "exec", "resume", "--skip-git-repo-check", sid, prompt]
        return ["codex", "exec", "--skip-git-repo-check", prompt]
    if agent == "agy":
        return ["agy", "-p", prompt]
    if agent == "aside":
        return ["aside", prompt]
    raise ValueError(f"Unsupported agent: {agent}")


def run_task(task):
    tid = task["id"]
    agent = task.get("agent") or "claude"
    prompt = task.get("prompt") or ""
    sid = task.get("session_id") or ""
    cwd = RUNS_DIR / tid
    cwd.mkdir(parents=True, exist_ok=True)

    lock = locks.get(agent)
    if not lock:
        api_post("/result", {"id": tid, "status": "error", "note": f"미지원 AI: {agent}", "log": ""})
        return

    if not shutil.which(agent):
        api_post("/result", {"id": tid, "status": "error", "note": f"{agent} 미설치", "log": ""})
        return

    with lock:
        stop_evt = threading.Event()
        start = time.time()

        def heartbeat():
            while not stop_evt.wait(2.5):
                elapsed = int(time.time() - start)
                try:
                    api_post("/progress", {"id": tid, "note": f"{agent} 실행 중 ({elapsed}초)", "log": ""})
                except Exception:
                    pass

        hb = threading.Thread(target=heartbeat, daemon=True)
        hb.start()
        try:
            cmd = build_cmd(agent, prompt, sid)
            proc = subprocess.run(cmd, cwd=str(cwd), capture_output=True, text=True, timeout=600)
            out = (proc.stdout or "")[-3500:]
            err = (proc.stderr or "")[-1000:]
            new_sid = sid
            if agent == "claude" and proc.returncode == 0:
                try:
                    parsed = json.loads(proc.stdout)
                    new_sid = parsed.get("session_id") or sid
                    out = str(parsed.get("result") or out)[-3500:]
                except Exception:
                    pass
            save_session(agent, new_sid)
            if proc.returncode == 0:
                api_post("/result", {"id": tid, "status": "done", "note": "완료", "log": out, "session_id": new_sid})
            else:
                api_post("/result", {"id": tid, "status": "error", "note": f"종료 코드 {proc.returncode}", "log": (err or out)[-3500:], "session_id": new_sid})
        except Exception as e:
            api_post("/result", {"id": tid, "status": "error", "note": str(e)[:120], "log": str(e)})
        finally:
            stop_evt.set()


def main():
    agents = detect_agents()
    for i in range(5):
        try:
            api_post("/register", {"pc_name": PC_NAME, "agents": agents})
            print("[OK] 릴레이 등록 완료:", RELAY_URL)
            break
        except Exception as e:
            print(f"[재시도 {i+1}/5] 등록 실패:", e)
            time.sleep(2)
    else:
        raise SystemExit(
            "[중단] 릴레이 등록 5회 실패 — ① Claim URL로 Cloudflare 계정 연결을 마쳤는지, "
            "② RELAY_TOKEN secret이 등록됐는지 확인한 뒤 다시 실행해 주세요."
        )

    with concurrent.futures.ThreadPoolExecutor(max_workers=4) as pool:
        print("[대기] 작업 폴링 중... (종료: Ctrl+C)")
        while True:
            try:
                res = api_post("/poll", {})
                task = res.get("task")
                if task:
                    print(f"[수신] {task.get('id')} ({task.get('agent')}) {task.get('title')}")
                    pool.submit(run_task, task)
                else:
                    time.sleep(2)
            except KeyboardInterrupt:
                print("\n[종료] 브리지를 중지했습니다.")
                break
            except Exception as e:
                print("[경고] 폴링 오류:", e)
                time.sleep(3)


if __name__ == "__main__":
    main()
EOF
chmod +x "$BRIDGE_FILE"

# 5. Cloudflare Workers 배포 (무료 티어, 임시 계정 우선 → 로그인 시 일반 배포)
echo ""
echo "[3/5] Cloudflare Workers 중계기 배포 중... (1~2분 소요, 영어 로그 정상)"
cd "$WORKER_DIR"
DEPLOY_OUT="$(mktemp)"
set +e
npx --yes wrangler@latest deploy --temporary >"$DEPLOY_OUT" 2>&1
RC=$?
set -e
cat "$DEPLOY_OUT"

if [ "$RC" -ne 0 ]; then
  echo ""
  echo "[안내] --temporary 실패 → 기존 로그인 계정으로 일반 배포를 시도합니다."
  npx --yes wrangler@latest deploy | tee "$DEPLOY_OUT"
fi

RELAY_URL="$(grep -Eo 'https://[a-zA-Z0-9._-]+\.workers\.dev' "$DEPLOY_OUT" | head -n 1 || true)"
CLAIM_URL="$(grep -Eo 'https://dash\.cloudflare\.com/claim-preview\?[^[:space:]]+' "$DEPLOY_OUT" | head -n 1 || true)"
rm -f "$DEPLOY_OUT"

if [ -z "$RELAY_URL" ]; then
  echo "[중단] workers.dev 주소를 찾지 못했습니다. 위 로그를 AI 비서 채팅에 붙여넣어 주세요."
  exit 1
fi

echo "$RELAY_URL" > "$URL_FILE"

# Secret 등록 (실패 시 안내)
echo ""
echo "[4/5] Bearer 토큰(RELAY_TOKEN) Worker Secret 등록 중..."
if ! printf '%s' "$RELAY_TOKEN" | npx --yes wrangler@latest secret put RELAY_TOKEN >/dev/null 2>&1; then
  echo "[주의] 자동 secret 등록이 실패했습니다. 임시 계정 claim 완료 후 아래 명령을 한 번 실행하세요:"
  echo "  cd $WORKER_DIR && npx wrangler login && npx wrangler secret put RELAY_TOKEN < $TOKEN_FILE"
  echo "  그다음: RELAY_URL=\"\$(cat $URL_FILE)\" RELAY_TOKEN=\"\$(cat $TOKEN_FILE)\" python3 $BRIDGE_FILE"
fi

# Claim URL 자동 오픈
if [ -n "$CLAIM_URL" ]; then
  echo ""
  echo "[중요] 60분 내 Claim URL에서 무료 Cloudflare 계정 연결을 마쳐야 삭제되지 않습니다!"
  echo "Claim URL: $CLAIM_URL"
  open "$CLAIM_URL" 2>/dev/null || true
fi

# /health 검증 (curl 기본 헤더는 Cloudflare 봇 확인에 막힐 수 있어 커스텀 User-Agent 사용)
echo ""
echo "[5/5] /health 검증 중..."
curl -sS -H "User-Agent: $BRIDGE_UA" "$RELAY_URL/health" || true
echo ""

SUMMARY="$(printf '주소: %s\n토큰: %s' "$RELAY_URL" "$RELAY_TOKEN")"
echo ""
echo "========================================="
echo "$SUMMARY"
echo "========================================="
if printf '%s' "$SUMMARY" | pbcopy 2>/dev/null; then
  echo "복사 완료! AI 비서 채팅창에 그대로 붙여넣어 주세요."
else
  echo "(자동 복사 실패 — 위 '주소:'와 '토큰:' 2줄을 직접 복사해 붙여넣어 주세요.)"
fi
echo ""
echo "[팁] 이 릴레이에 밖에서 직접 요청(curl 등)할 때는 꼭 커스텀 User-Agent 헤더를 붙이세요."
echo "      curl -sS -H 'User-Agent: $BRIDGE_UA' \"$RELAY_URL/health\""
echo "      curl 기본 헤더는 Cloudflare 봇 확인(Managed Challenge)에 걸려 403 'Just a moment...' 가 뜰 수 있습니다."
echo "[주의] 맥 절전·터미널 종료 시 원격 실행이 멈춥니다. (시스템 설정 > 잠금 화면 > '디스플레이가 꺼져 있어도 잠자기 방지' 또는 별도 터미널에서 caffeinate -dimsu)"
echo "[중지] 이 창에서 Ctrl+C"
echo "[삭제] Ctrl+C 로 멈춘 뒤 rm -rf $BASE_DIR  (Cloudflare 대시보드 > Workers 에서 $WORKER_NAME 삭제)"
echo ""

RELAY_URL="$RELAY_URL" RELAY_TOKEN="$RELAY_TOKEN" RB_PC_NAME="$PC_NAME" python3 "$BRIDGE_FILE"
