#!/usr/bin/env python3
"""Staging "Cihaz 2" test betiği — YALNIZ STAGING.

Telefon (cihaz 1) staging beta APK ile A hesabında açıkken, bu betik ikinci bir
cihazmış gibi davranır: A'nın global timer'ını başlatır/durdurur, B olarak A'yı
dürter ve sunucu izlerinden telefonun değişikliği ne zaman aldığını okur.

Sırlar betikte YOK; hepsi repo kökündeki `.env.staging-test`'ten okunur
(.gitignore `.env.*` ile dışarıda). Hedef proje sabit: staging.

Komutlar:
  setup-group        A "Staging Test" grubunu açar, B davet koduyla katılır (bir kez)
  start [--hold S]   A'nın timer'ını cihaz-2'den başlatır; --hold ile S sn heartbeat
  stop               A'nın çalışan timer'ını cihaz-2'den durdurur
  nudge [mesaj]      B, A'yı ortak grupta dürter
  status             A'nın timer snapshot'ı + (yetki varsa) cihazlar ve son teslimatlar
  watch-sync [--timeout S]
                     son start/stop'tan sonra telefonun ack/teslimat izini bekler
  sql                ayrıcalıklı okuma sorgularını yazdırır (Supabase MCP ile koşmak için)

Ayrıcalıklı okuma (push_devices, notification_deliveries, global_timer_device_state
RLS ile kullanıcıya kapalı): ortamda SUPABASE_ACCESS_TOKEN varsa Management API
`database/query` ucu staging ref'iyle kullanılır; yoksa SQL yazdırılır.
"""

from __future__ import annotations

import argparse
import json
import os
import sys
import time
import urllib.error
import urllib.request
import uuid
from datetime import datetime, timezone
from pathlib import Path

STAGING_REF = "rskiuyjabyzelqododpa"
STAGING_URL = f"https://{STAGING_REF}.supabase.co"
MGMT_QUERY_URL = f"https://api.supabase.com/v1/projects/{STAGING_REF}/database/query"

REPO_ROOT = Path(__file__).resolve().parents[2]
ENV_FILE = REPO_ROOT / ".env.staging-test"
STATE_FILE = REPO_ROOT / ".env.staging-test.state.json"  # .env.* → gitignored

# Cihaz-2 kimliği: her hesap için sabit, telefondan farklı installation id.
INSTALLATION_PREFIX = "staging-device2-tooling-"
# FCM'nin kabul etmeyeceği sahte token: cihaz-2'ye giden timer_sync push'u
# `failed` olur; bu beklenen gürültüdür (telefonun teslimatı ayrı satırdır).
FAKE_TOKEN_PREFIX = "staging-device2-no-fcm-"


def die(msg: str, code: int = 1) -> None:
    print(f"HATA: {msg}", file=sys.stderr)
    sys.exit(code)


def load_env() -> dict[str, str]:
    if not ENV_FILE.exists():
        die(f"{ENV_FILE} yok")
    env: dict[str, str] = {}
    for line in ENV_FILE.read_text().splitlines():
        line = line.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        k, v = line.split("=", 1)
        env[k.strip()] = v.strip()
    url = env.get("STAGING_SUPABASE_URL", STAGING_URL).rstrip("/")
    if url != STAGING_URL:
        die("STAGING_SUPABASE_URL staging değil; betik yalnız staging'e konuşur")
    for key in ("STAGING_SUPABASE_ANON_KEY", "STAGING_TEST_A_EMAIL",
                "STAGING_TEST_A_PASSWORD", "STAGING_TEST_B_EMAIL",
                "STAGING_TEST_B_PASSWORD"):
        if not env.get(key):
            die(f"{key} .env.staging-test içinde eksik")
    return env


def set_env_value(key: str, value: str) -> None:
    lines = ENV_FILE.read_text().splitlines()
    out, done = [], False
    for line in lines:
        if line.startswith(f"{key}="):
            out.append(f"{key}={value}")
            done = True
        else:
            out.append(line)
    if not done:
        out.append(f"{key}={value}")
    ENV_FILE.write_text("\n".join(out) + "\n")


def load_state() -> dict:
    try:
        return json.loads(STATE_FILE.read_text())
    except (OSError, ValueError):
        return {}


def save_state(state: dict) -> None:
    STATE_FILE.write_text(json.dumps(state, indent=2))
    os.chmod(STATE_FILE, 0o600)


def now_iso() -> str:
    return datetime.now(timezone.utc).isoformat()


def parse_ts(value: str | None) -> datetime | None:
    if not value:
        return None
    v = value.replace("Z", "+00:00").replace(" ", "T")
    # Postgres mikro/nano saniye kesirlerini 6 haneye indir.
    if "." in v:
        head, rest = v.split(".", 1)
        frac = "".join(ch for ch in rest if ch.isdigit())
        tz = rest[len(frac):]
        v = f"{head}.{frac[:6].ljust(6, '0')}{tz}"
    dt = datetime.fromisoformat(v)
    return dt if dt.tzinfo else dt.replace(tzinfo=timezone.utc)


# --------------------------------------------------------------------- HTTP
def http(method: str, url: str, headers: dict, body=None):
    data = None if body is None else json.dumps(body).encode()
    req = urllib.request.Request(url, data=data, method=method, headers={
        "Content-Type": "application/json", "User-Agent": "staging-device2/1",
        **headers})
    try:
        with urllib.request.urlopen(req, timeout=30) as resp:
            raw = resp.read()
            return json.loads(raw) if raw else None
    except urllib.error.HTTPError as e:
        detail = e.read().decode(errors="replace")
        raise RuntimeError(f"{e.code} {url.split('?')[0]}: {detail}") from None


class Session:
    def __init__(self, env: dict, who: str):
        self.env, self.who = env, who
        self.anon = env["STAGING_SUPABASE_ANON_KEY"]
        res = http("POST", f"{STAGING_URL}/auth/v1/token?grant_type=password",
                   {"apikey": self.anon},
                   {"email": env[f"STAGING_TEST_{who}_EMAIL"],
                    "password": env[f"STAGING_TEST_{who}_PASSWORD"]})
        self.token = res["access_token"]
        self.user_id = res["user"]["id"]

    def rpc(self, name: str, params: dict | None = None):
        return http("POST", f"{STAGING_URL}/rest/v1/rpc/{name}",
                    {"apikey": self.anon,
                     "Authorization": f"Bearer {self.token}"}, params or {})

    def register_device2(self) -> str:
        """Uygulamanın `register_push_device` çağrısının aynısı; idempotent.

        Bildirim türleri kapalı: dürtme/duyuru yalnız telefona gitsin.
        `disabled_at` her çağrıda sıfırlanır (sahte token dispatcher tarafından
        kapatılmış olsa bile cihaz-2 yeniden etkin olur).
        """
        rows = self.rpc("register_push_device", {
            "p_installation_id": INSTALLATION_PREFIX + self.user_id,
            "p_fcm_token": FAKE_TOKEN_PREFIX + self.user_id,
            "p_app_channel": "beta", "p_app_version": "device2-tooling",
            "p_build_number": 0, "p_locale": "tr", "p_time_zone": "Europe/Istanbul",
            "p_nudge_enabled": False, "p_announcement_enabled": False,
            "p_update_enabled": False, "p_quiet_hours_enabled": False,
            "p_quiet_start_minutes": 0, "p_quiet_end_minutes": 0,
            "p_platform": "android"})
        return rows[0]["device_id"]

    def snapshot(self, device_id: str | None = None) -> dict:
        return self.rpc("get_global_timer_v2_snapshot", {"p_device_id": device_id})

    def command(self, device_id: str, action: str, run_id=None, revision=None):
        # `SupabaseGlobalTimerRepository.applyCommand` ile birebir aynı biçim.
        return self.rpc("apply_global_timer_command", {
            "p_command_id": str(uuid.uuid4()),
            "p_device_id": device_id,
            "p_action": action,
            "p_run_id": run_id,
            "p_expected_run_revision": revision,
            "p_client_occurred_at": now_iso(),
            "p_payload": {"origin": "app"},
            "p_protocol_version": 2,
        })


# ------------------------------------------------------- ayrıcalıklı okuma
def privileged_query(sql: str):
    token = os.environ.get("SUPABASE_ACCESS_TOKEN")
    if not token:
        return None
    return http("POST", MGMT_QUERY_URL,
                {"Authorization": f"Bearer {token}"}, {"query": sql})


def sql_devices(user_id: str) -> str:
    return f"""select d.id, d.installation_id like '{INSTALLATION_PREFIX}%' as is_device2,
  d.app_channel, d.app_version, d.build_number, d.nudge_enabled,
  length(d.fcm_token) as token_len, d.last_seen_at, d.disabled_at, d.last_error_code,
  s.last_seen_state_version, s.last_applied_state_version, s.last_apply_status,
  s.last_seen_at as timer_last_seen_at
from public.push_devices d
left join public.global_timer_device_state s on s.user_id = d.user_id and s.device_id = d.id
where d.user_id = '{user_id}' order by d.registered_at;"""


def sql_deliveries(user_id: str, limit: int = 10) -> str:
    return f"""select o.created_at, o.notification_type, o.status as outbox_status,
  o.payload->>'state_version' as state_version, dl.device_id, dl.status as delivery_status,
  dl.attempts, dl.sent_at, dl.last_error_code
from public.notification_outbox o
left join public.notification_deliveries dl on dl.outbox_id = o.id
where o.recipient_id = '{user_id}'
order by o.created_at desc limit {limit};"""


def print_rows(title: str, rows) -> None:
    print(f"\n== {title}")
    if not rows:
        print("  (kayıt yok)")
        return
    for r in rows:
        print("  " + json.dumps(r, ensure_ascii=False, default=str))


# ---------------------------------------------------------------- komutlar
def cmd_setup_group(env, args):
    if env.get("STAGING_TEST_GROUP_ID"):
        print("Grup zaten var:", env["STAGING_TEST_GROUP_ID"])
        return
    a, b = Session(env, "A"), Session(env, "B")
    group = a.rpc("create_group_with_access", {
        "p_name": args.name, "p_visibility": "private",
        "p_member_limit": 10, "p_time_zone": "Europe/Istanbul"})
    joined = b.rpc("join_group", {"p_code": group["invite_code"]})
    if joined["id"] != group["id"]:
        die("B farklı bir gruba katıldı")
    set_env_value("STAGING_TEST_GROUP_ID", group["id"])
    print(f"Grup hazır: {group['name']} id={group['id']} (A admin, B üye)")


def cmd_start(env, args):
    a = Session(env, "A")
    dev = a.register_device2()
    snap = a.command(dev, "start")
    run = snap.get("run") or {}
    print(f"start → result={snap.get('result_code')} state_version={snap.get('state_version')} "
          f"run={run.get('id')} rev={run.get('run_revision')} controller=cihaz-2")
    save_state({"action": "start", "sent_at": now_iso(), "device2_id": dev,
                "state_version": snap.get("state_version"), "run_id": run.get("id")})
    if args.hold and run.get("id"):
        # Kira 150 sn; telefon koşunun sahibi olmadıkça heartbeat atmayabilir.
        end = time.time() + args.hold
        while time.time() < end:
            time.sleep(min(60, max(1, end - time.time())))
            try:
                hb = a.command(dev, "heartbeat", run["id"])
                print(f"  heartbeat {datetime.now().strftime('%H:%M:%S')} "
                      f"lease={(hb.get('run') or {}).get('lease_expires_at')}")
            except RuntimeError as e:
                print(f"  heartbeat durdu: {e}")
                break


def cmd_stop(env, args):
    a = Session(env, "A")
    dev = a.register_device2()
    run = a.snapshot().get("run")
    if not run or run.get("status") != "running":
        print("Çalışan koşu yok; stop gönderilmedi.")
        return
    snap = a.command(dev, "stop", run["id"], run["run_revision"])
    print(f"stop → result={snap.get('result_code')} state_version={snap.get('state_version')} "
          f"run={run['id']} (rev {run['run_revision']}→{run['run_revision'] + 1})")
    save_state({"action": "stop", "sent_at": now_iso(), "device2_id": dev,
                "state_version": snap.get("state_version"), "run_id": run["id"]})


def cmd_nudge(env, args):
    group = env.get("STAGING_TEST_GROUP_ID")
    if not group:
        die("STAGING_TEST_GROUP_ID boş; önce `setup-group`")
    b = Session(env, "B")
    a_id = Session(env, "A").user_id
    row = b.rpc("send_nudge", {"p_group_id": group, "p_recipient_id": a_id,
                               "p_message": args.message})
    print(f"nudge → id={row.get('id')} created_at={row.get('created_at')} (B→A)")


def cmd_status(env, args):
    a = Session(env, "A")
    snap = a.snapshot()
    run = snap.get("run")
    print(f"A={a.user_id} state_version={snap.get('state_version')} server_time={snap.get('server_time')}")
    if run:
        print(f"timer: {run.get('status')} run={run.get('id')} rev={run.get('run_revision')} "
              f"started={run.get('effective_started_at')} lease={run.get('lease_expires_at')} "
              f"expired={run.get('lease_expired')} controller={run.get('controller_device_id')}")
    else:
        print("timer: çalışmıyor")
    dev_sql, del_sql = sql_devices(a.user_id), sql_deliveries(a.user_id)
    try:
        devices, deliveries = privileged_query(dev_sql), privileged_query(del_sql)
    except RuntimeError as e:
        print(f"Ayrıcalıklı okuma başarısız: {e}")
        devices = deliveries = None
    if devices is None:
        print("\nCihaz/teslimat tabloları RLS ile kullanıcıya kapalı. SUPABASE_ACCESS_TOKEN yok;"
              " şu SQL'leri staging'de (Supabase MCP execute_sql) koşun:\n")
        print(dev_sql, "\n")
        print(del_sql)
        return
    print_rows("A'nın cihazları (is_device2=false olan telefondur; token_len>0 → FCM token kayıtlı)", devices)
    print_rows("Son bildirimler / teslimatlar (sent/failed/pending)", deliveries)


def cmd_watch_sync(env, args):
    state = load_state()
    if not state.get("sent_at"):
        die("Önce `start` ya da `stop` çalıştırın")
    a = Session(env, "A")
    t0 = parse_ts(state["sent_at"])
    target = state.get("state_version") or 0
    print(f"Son komut: {state['action']} @ {state['sent_at']} state_version={target}")
    sql = f"""select d.id as device_id, s.last_seen_state_version, s.last_applied_state_version,
  s.last_apply_status, s.last_seen_at,
  (select min(dl.sent_at) from public.notification_deliveries dl
     join public.notification_outbox o on o.id = dl.outbox_id
    where dl.device_id = d.id and o.notification_type = 'timer_sync'
      and (o.payload->>'state_version')::bigint = {int(target)}) as push_sent_at
from public.push_devices d
left join public.global_timer_device_state s on s.user_id = d.user_id and s.device_id = d.id
where d.user_id = '{a.user_id}' and d.installation_id not like '{INSTALLATION_PREFIX}%'
  and d.disabled_at is null;"""
    if not os.environ.get("SUPABASE_ACCESS_TOKEN"):
        print("\nSUPABASE_ACCESS_TOKEN yok → otomatik bekleme yapılamaz. Telefonun izi şu SQL ile okunur"
              " (last_seen_state_version >= hedef olduğunda last_seen_at - komut_zamanı = gecikme):\n")
        print(sql)
        return
    deadline = time.time() + args.timeout
    while True:
        rows = privileged_query(sql) or []
        done = False
        for r in rows:
            seen = int(r.get("last_seen_state_version") or 0)
            ts = parse_ts(r.get("last_seen_at"))
            push = parse_ts(r.get("push_sent_at"))
            line = f"  telefon {r['device_id'][:8]} seen_v={seen} status={r.get('last_apply_status')}"
            if push:
                line += f" push_sent=+{(push - t0).total_seconds():.1f}s"
            if seen >= target and ts and ts >= t0:
                line += f" ACK=+{(ts - t0).total_seconds():.1f}s"
                done = True
            print(line)
        if done:
            print("Telefon yeni durumu onayladı (ack_global_timer_v2_snapshot).")
            return
        if not rows:
            print("A için etkin telefon cihazı yok (uygulama henüz FCM token kaydetmemiş).")
            return
        if time.time() > deadline:
            print(f"{args.timeout} sn içinde ack yok: telefon arka planda/uykuda olabilir;"
                  " ön planda değilse uzlaştırma ancak FCM ya da uygulama açılınca olur.")
            return
        time.sleep(2)


def cmd_sql(env, args):
    a = Session(env, "A")
    print(sql_devices(a.user_id), "\n")
    print(sql_deliveries(a.user_id))


def main() -> None:
    p = argparse.ArgumentParser(description="Staging cihaz-2 test betiği (yalnız staging)")
    sub = p.add_subparsers(dest="cmd", required=True)
    g = sub.add_parser("setup-group")
    g.add_argument("--name", default="Staging Test")
    s = sub.add_parser("start")
    s.add_argument("--hold", type=int, default=0, help="S sn boyunca 60 sn'de bir heartbeat")
    sub.add_parser("stop")
    n = sub.add_parser("nudge")
    n.add_argument("message", nargs="?", default="cihaz-2 test dürtmesi")
    sub.add_parser("status")
    w = sub.add_parser("watch-sync")
    w.add_argument("--timeout", type=int, default=90)
    sub.add_parser("sql")
    args = p.parse_args()
    env = load_env()
    handlers = {"setup-group": cmd_setup_group, "start": cmd_start, "stop": cmd_stop,
                "nudge": cmd_nudge, "status": cmd_status, "watch-sync": cmd_watch_sync,
                "sql": cmd_sql}
    try:
        handlers[args.cmd](env, args)
    except RuntimeError as e:
        die(str(e))


if __name__ == "__main__":
    main()
